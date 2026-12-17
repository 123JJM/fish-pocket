// The widgets part of check.mjs: each widget of app.json's "widgets" put together, run and drawn the
// way the app does it, with the same runtime script (widget-runtime-1.js) and the same contract
// (../widget-api.json), on a copy of the app's saved data. At every size it declares, now and at the
// next moments it names, and again after each of its buttons. What the words and boxes look like on
// the phone it cannot tell: the app's own drawings, at fishapp://<id>/__fishapp/widgets, show that.
import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';
import { fileURLToPath } from 'node:url';

const here = path.dirname(fileURLToPath(import.meta.url));
export const contract = JSON.parse(fs.readFileSync(path.join(here, '../widget-api.json'), 'utf8'));
const limits = Object.fromEntries(Object.entries(contract.limits).map(([name, limit]) => [name, limit.value]));
// In the app the bundle is /opt/dsh; in the repository, the sources.
const script = (name) => {
  const file = [`/opt/dsh/${name}`, path.join(here, '../../../../app/DshIOS/MiniApps/SDK', name)].find((candidate) => fs.existsSync(candidate));
  return file && fs.readFileSync(file, 'utf8');
};

/** A widget's files as one script: what MiniAppWidgetBundler.swift makes. */
export function bundle(folder, entry, sucrase) {
  const modules = new Map();
  const queue = [entry];
  while (queue.length) {
    const name = queue.pop();
    if (modules.has(name)) continue;
    const file = path.join(folder, name);
    if (!fs.existsSync(file)) {
      modules.set(name, `throw new Error(${JSON.stringify(`${name} does not exist`)});`);
      continue;
    }
    const source = fs.readFileSync(file, 'utf8');
    if (name.endsWith('.json')) {
      modules.set(name, `module.exports = ${source};`);
      continue;
    }
    const code = sucrase.transform(source, {
      transforms: [.../\.tsx?$/.test(name) ? ['jsx', 'typescript'] : ['jsx'], 'imports'],
      jsxRuntime: 'automatic', jsxImportSource: 'fishpocket/widget', production: true, filePath: name,
    }).code;
    modules.set(name, code);
    for (const match of code.matchAll(/\brequire\((["'])(\.{1,2}\/[^"']+)\1\)/g)) {
      const next = path.posix.join(path.posix.dirname(name), match[2]);
      if (next.startsWith('..')) throw new Error(`${name}: "${match[2]}" is outside the app's folder`);
      queue.push(next);
    }
  }
  const body = [...modules].map(([name, code]) => `${JSON.stringify(name)}: function (module, exports, require) {\n${code}\n}`).join(',\n');
  // The line each file's code begins after, for errors to name the file and line the agent wrote.
  let line = 2;
  const lines = {};
  for (const [name, code] of modules) { lines[name] = line; line += code.split('\n').length + 2; }
  return { code: `__widget.define({\n${body}\n}, ${JSON.stringify(entry)}, ${JSON.stringify(lines)});\n`, files: [...modules.keys()] };
}

/** One widget's script, running: `load`, `act`, `moments` and `draw` as MiniAppWidgetRuntime.swift calls them. */
export class Widget {
  /**
   * @param code - what `bundle` made.
   * @param data - the app's saved data, key → value; the widget's writes land in it.
   * @param sdk - the version app.json asks for: what came later does not exist for it.
   * @param fetch - sends a request: `(url, init) => Promise<Response>`.
   */
  constructor(code, { data = {}, sdk, fetch = globalThis.fetch, log = () => {} } = {}) {
    this.data = new Map(Object.entries(data).map(([key, value]) => [key, JSON.stringify(value)]));
    this.read = 0;
    this.waiting = new Map();
    this.next = 0;
    this.context = vm.createContext({}, { microtaskMode: 'afterEvaluate' });
    const native = {
      language: 'zh-Hans',
      post: (method, args, id) => this.later(`__fishpocketReply(${id}, ${JSON.stringify(this.storage(method, JSON.parse(args)))})`),
      timer: (id, ms, repeats) => {
        const fire = () => this.enter(`__fishpocketFire(${id})`);
        const timer = repeats ? setInterval(fire, Math.max(ms, 1000)) : setTimeout(fire, Math.max(ms, 10));
        timer.unref?.();
      },
      clear: () => {},
      log,
      fetch: (id, url, method, headers, body) => {
        this.request(fetch, url, { method, headers: JSON.parse(headers), body }).then((result) => this.enter(`__fishpocketFetched(${id}, ${JSON.stringify(JSON.stringify(result))})`));
      },
    };
    const boot = { version: sdk ?? contract.since, methods: Object.fromEntries(['get', 'set', 'remove', 'keys'].map((name) => [`storage.${name}`, { available: true }])) };
    this.context.__fishpocketNative = native;
    this.context.__widgetSettle = (id, ok, text) => {
      const settle = this.waiting.get(id);
      this.waiting.delete(id);
      settle?.(ok, text);
    };
    this.context.__widgetApi = null;
    this.enter(`var __fishpocketBoot = ${JSON.stringify(boot)};`);
    this.enter(script('miniapp-background.js'), 'miniapp-background.js');
    this.enter(script('miniapp-sdk.js'), 'miniapp-sdk.js');
    this.enter('delete globalThis.webkit; delete globalThis.__fishpocketNative;');
    this.enter(`globalThis.__widgetApi = ${JSON.stringify(contract)}; globalThis.__widgetSdk = ${JSON.stringify(sdk ?? null)};`);
    this.enter(script('widget-runtime-1.js'), 'widget-runtime-1.js');
    this.enter(code, 'fishapp://widget.js');
  }

  enter(source, filename) {
    try {
      return vm.runInContext(source, this.context, { filename, timeout: limits.computeSeconds * 1000 });
    } catch (error) {
      if (error?.code !== 'ERR_SCRIPT_EXECUTION_TIMEOUT') throw error;
      const stuck = new Error(`ran for more than ${limits.computeSeconds} seconds without a pause: is there a loop that never ends?`);
      for (const settle of this.waiting.values()) settle(false, stuck.message);
      this.waiting.clear();
      throw stuck;
    }
  }

  later(source) {
    setImmediate(() => { try { this.enter(source); } catch { /* told to whoever waits */ } });
  }

  async request(fetch, url, init) {
    try {
      if (!/^https?:\/\/(?!localhost|127\.|\[?::1|0\.0\.0\.0)/i.test(url)) throw new Error(`fetch takes an http or https address on the internet, not ${url}`);
      const response = await fetch(url, { ...init, signal: AbortSignal.timeout(limits.waitSeconds * 1000) });
      const body = await response.text();
      this.spend(Buffer.byteLength(body));
      return { status: response.status, statusText: response.statusText, url: response.url || url, redirected: response.redirected, headers: Object.fromEntries(response.headers ?? []), body };
    } catch (error) {
      return { error: error.cause?.message ?? error.message };
    }
  }

  spend(bytes) {
    this.read += bytes;
    if (this.read > limits.loadBytes) throw Object.assign(new Error(`A widget can read at most ${limits.loadBytes >> 10} KB each time it is drawn, storage and network together. Save a short summary for it under a key of its own.`), { code: 'too-large' });
  }

  storage(method, args) {
    try {
      switch (method) {
        case 'storage.keys': return `{"value":${JSON.stringify([...this.data.keys()].sort())}}`;
        case 'storage.get':
          this.spend(Buffer.byteLength(this.data.get(args.key) ?? ''));
          return `{"value":${this.data.get(args.key) ?? 'null'}}`;
        case 'storage.set': this.data.set(args.key, args.json); return '{"value":null}';
        case 'storage.remove': this.data.delete(args.key); return '{"value":null}';
        default: return JSON.stringify({ error: { code: 'unavailable', message: `fishpocket.${method} does not work in a widget: it has fishpocket.storage and fetch.` } });
      }
    } catch (error) {
      return JSON.stringify({ error: { code: error.code ?? 'failed', message: error.message } });
    }
  }

  call(name, ...args) {
    const id = ++this.next;
    return new Promise((resolve, reject) => {
      const timer = setTimeout(() => reject(new Error(`took longer than ${limits.waitSeconds} seconds`)), limits.waitSeconds * 1000);
      this.waiting.set(id, (ok, text) => {
        clearTimeout(timer);
        if (ok) resolve(text);
        else reject(new Error(text));
      });
      try {
        this.enter(`__widget.${name}(${[id, ...args].map((arg) => JSON.stringify(arg)).join(', ')})`);
      } catch (error) {
        clearTimeout(timer);
        reject(error);
      }
    });
  }

  load(now) { this.read = 0; return this.call('load', now); }
  act(action, args, now) { return this.call('act', action, args, now); }
  async moments(data, now, most = limits.redraws) { return JSON.parse(await this.call('moments', data, now, most)); }
  async draw(data, size, now) { return JSON.parse(await this.call('draw', data, size.name, size.width, size.height, now)); }

  /** What is wrong with `value` as `entry` of the contract, or null. */
  wrong(value, entry) {
    this.context.__args = JSON.stringify([value ?? null, entry]);
    return this.enter('(function () { var a = JSON.parse(__args); return __widget.check(a[0], a[1]); })()');
  }
}

const buttons = (node, found = []) => {
  if (!node) return found;
  if (node.e === 'Button') found.push({ action: node.p.action, args: node.p.args });
  for (const child of node.c ?? []) buttons(child, found);
  return found;
};

// The symbols iOS 17.0 has (scripts/build-symbol-names.mjs in the repository makes the list).
const names = new Set(fs.readFileSync(path.join(here, 'sf-symbols-17.txt'), 'utf8').split('\n'));
const symbols = (node) => [
  ...node.e === 'Icon' && !names.has(node.p.name) ? [`<Icon name="${node.p.name}">: iOS 17 has no symbol of that name`] : [],
  ...(node.c ?? []).flatMap(symbols),
];

// The app's own picture files, which the app copies to where a widget can read them.
const PICTURE_BYTES = 2 << 20;
const pictures = (node, folder) => [
  ...node.e === 'Image' && !node.p.src.startsWith('data:') ? [path.join(folder, node.p.src)].flatMap((file) => {
    if (!fs.existsSync(file)) return [`<Image src="${node.p.src}">: the app's folder has no such file (the path is from the app's folder)`];
    return fs.statSync(file).size > PICTURE_BYTES ? [`<Image src="${node.p.src}">: the file is over ${PICTURE_BYTES >> 20} MB. Make it smaller: a widget is at most about 1200 pixels wide`] : [];
  }) : [],
  ...(node.c ?? []).flatMap((child) => pictures(child, folder)),
];

/**
 * Runs every widget `json.widgets` declares.
 * @param report - `(file or null, message)` for each thing to fix.
 * @param warn - the same, for what may be as it should be.
 * @returns the files the widgets load, and how many widgets were drawn.
 */
export async function checkWidgets({ folder, json, data = {}, sucrase, report, warn = () => {}, fetch, now = Date.now() }) {
  const files = new Set();
  let drawn = 0;
  if (typeof json.widgets !== 'object' || !json.widgets || Array.isArray(json.widgets)) {
    report('app.json', '"widgets" should be an object: {"today": {"api": 1, "name": …, "file": "widgets/today.jsx", "sizes": ["small"]}}');
    return { files, drawn };
  }
  const checker = new Widget('');
  for (const [key, spec] of Object.entries(json.widgets)) {
    const say = (message) => report('app.json', `widget "${key}": ${message}`);
    if (!/^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$/.test(key)) { say('its key must be lower-case letters, digits and hyphens'); continue; }
    if (typeof spec !== 'object' || !spec) { say('should be an object'); continue; }
    let sound = true;
    for (const name of Object.keys(spec)) if (!contract.manifest[name]) say(`has no "${name}" (it has ${Object.keys(contract.manifest).join(', ')})`);
    for (const [name, entry] of Object.entries(contract.manifest)) {
      if (spec[name] === undefined || spec[name] === null) {
        if (entry.required) { say(`needs "${name}": ${entry.summary}`); sound = false; }
        continue;
      }
      const values = name === 'sizes' && Array.isArray(spec.sizes) ? spec.sizes : null;
      const wrong = values ? (values.length ? values.map((size) => checker.wrong(size, entry.items)).find(Boolean) : 'names no size') : checker.wrong(spec[name], entry);
      if (wrong) { say(`"${name}" ${wrong}`); sound = false; }
    }
    if (!sound) continue;
    let made;
    try {
      if (!fs.existsSync(path.join(folder, spec.file))) throw new Error('does not exist');
      made = bundle(folder, spec.file, sucrase);
      made.files.forEach((name) => files.add(name));
    } catch (error) {
      report(spec.file, error.message);
      continue;
    }
    const found = new Set();
    const tell = (where, message) => { if (!found.has(message)) { found.add(message); report(spec.file, where ? `${message} (${where})` : message); } };
    try {
      const widget = new Widget(made.code, { data, sdk: typeof json.sdk === 'string' ? json.sdk : undefined, fetch, log: (level, text) => { if (level === 'error') warn(spec.file, `console.error: ${text}`); } });
      const taps = new Map();
      for (const name of JSON.parse(widget.enter('JSON.stringify(__widget.exports())'))) {
        if (!['default', 'load', 'actions', 'redrawAt'].includes(name)) tell('', `exports "${name}": a widget exports default, load, actions and redrawAt`);
      }
      const draw = async (where) => {
        let loaded;
        try { loaded = await widget.load(now); } catch (error) { throw new Error(`load: ${error.message}`); }
        const later = await widget.moments(loaded, now);
        if (later.problem) tell('', later.problem);
        const moments = [now, ...later.times];
        const sizes = Object.keys(contract.sizes);
        for (const placed of sizes) {
          // Placed in a size it has no layout for, it is drawn with the next smaller one.
          const name = sizes.slice(0, sizes.indexOf(placed) + 1).findLast((size) => spec.sizes.includes(size));
          if (!name) continue;
          const own = name === placed;
          const areas = [['', contract.sizes[placed].typical], [' on the smallest screen', contract.sizes[placed].smallest], [' on the largest', contract.sizes[placed].largest],
            ...contract.sizes[placed].wide ? [[' on an iPad, wide', contract.sizes[placed].wide]] : []];
          for (const [which, area] of own ? areas : areas.slice(0, 1)) {
            for (const moment of new Set([moments[0], moments[1] ?? now, moments.at(-1)])) {
              const picture = await widget.draw(loaded, { name, ...area }, moment);
              for (const problem of [...picture.problems, ...symbols(picture.tree), ...pictures(picture.tree, folder)]) tell(`${own ? name : `${name}, placed as ${placed}`}${which}${where}`, problem);
              for (const button of buttons(picture.tree)) taps.set(`${button.action} ${button.args}`, button);
            }
          }
        }
      };
      await draw('');
      drawn += 1;
      const before = [...widget.data];
      for (const { action, args } of taps.values()) {
        widget.data = new Map(before);
        try { await widget.act(action, args, now); } catch (error) { tell(`after tapping ${action}`, `action ${action}(${args}): ${error.message}`); continue; }
        await draw(`, after tapping ${action}`);
      }
      // Nothing saved yet: what the user sees the first time.
      if (before.length) {
        widget.data = new Map();
        await draw(', with nothing saved yet');
      }
    } catch (error) {
      tell('', error.message);
    }
  }
  return { files, drawn };
}
