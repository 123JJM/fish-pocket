// The contract for Mini App widgets: the registry (skills/mini-apps/widget-api.json) is well formed,
// docs/mini-app-widgets.md says the same, and the sample widgets in fixtures/widgets keep to it. The
// samples run here in a stand-in for the app's runtime, as of `NOW`; how they look is for the app to check.
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';
import vm from 'node:vm';

// The samples' data is written for this moment: Friday, 18 December 2026, 10:20.
process.env.TZ = 'Asia/Shanghai';
const NOW = new Date(2026, 11, 18, 10, 20).getTime();

const root = new URL('../../', import.meta.url).pathname;
const api = JSON.parse(fs.readFileSync(path.join(root, 'engine/skills/mini-apps/widget-api.json'), 'utf8'));
const sdk = JSON.parse(fs.readFileSync(path.join(root, 'engine/skills/mini-apps/sdk.json'), 'utf8'));
const doc = fs.readFileSync(path.join(root, 'docs/mini-app-widgets.md'), 'utf8');
const fixtures = path.join(root, 'engine/test/fixtures/widgets');

const KINDS = {
  string: (v) => typeof v === 'string',
  number: (v) => typeof v === 'number' && Number.isFinite(v),
  integer: (v) => Number.isInteger(v),
  boolean: (v) => typeof v === 'boolean',
  enum: () => true,
  object: (v) => v !== null && typeof v === 'object' && !Array.isArray(v),
  array: (v) => Array.isArray(v),
};

// What is wrong with `value` against an entry of the registry, or null.
function wrong(value, entry) {
  if (entry.anyOf) {
    const each = entry.anyOf.map((e) => wrong(value, e));
    return each.includes(null) ? null : each.at(-1);
  }
  if (entry.nullable && value === null) return null;
  if (!KINDS[entry.type]) return wrong(value, api.types[entry.type]);
  const shown = JSON.stringify(value)?.slice(0, 60);
  if (!KINDS[entry.type](value)) return `${shown} is not a ${entry.type}`;
  if (entry.type === 'enum' && !entry.values.includes(value)) return `${shown} is not one of ${entry.values.join(', ')}`;
  const measure = Array.isArray(value) ? value.length : value;
  if (entry.min !== undefined && measure < entry.min) return `${shown} is under ${entry.min}`;
  if (entry.max !== undefined && measure > entry.max) return `${shown} is over ${entry.max}`;
  if (entry.pattern && !new RegExp(entry.pattern).test(value)) return `${shown} is not written as it should be`;
  if (entry.props) return wrongProps(value, entry.props);
  if (entry.items) return Object.values(value).map((v) => wrong(v, entry.items)).find(Boolean) ?? null;
  return null;
}

const given = (value, entry) => value !== null && value !== undefined && (value !== false || entry?.type === 'boolean');

function wrongProps(props, entries) {
  for (const [name, entry] of Object.entries(entries)) {
    if (entry.required && !given(props[name], entry)) return `"${name}" is missing`;
  }
  for (const [name, value] of Object.entries(props)) {
    if (!entries[name]) return `there is no "${name}"`;
    const problem = given(value, entries[name]) ? wrong(value, entries[name]) : null;
    if (problem) return `${name}: ${problem}`;
  }
  return null;
}

const commonOf = (element) => (element.common === true ? Object.keys(api.common) : element.common);
const propsOf = (element) => ({ ...Object.fromEntries(commonOf(element).map((name) => [name, api.common[name]])), ...element.props });

// --- The registry ---------------------------------------------------------------------------------

const version = /^\d+\.\d+$/;
const older = (a, b) => {
  const [x, y] = [a, b].map((v) => v.split('.').map(Number));
  return x[0] - y[0] || x[1] - y[1];
};

// Every entry with a type, anywhere in the registry, with where it is.
function* entries(value, at = '') {
  if (!value || typeof value !== 'object') return;
  if (!Array.isArray(value) && (typeof value.type === 'string' || value.anyOf)) yield [at, value];
  for (const [key, child] of Object.entries(value)) yield* entries(child, `${at}/${key}`);
}

test('every type in the registry resolves, and no type leads back to itself', () => {
  for (const [at, entry] of entries(api)) {
    assert.ok(entry.anyOf || KINDS[entry.type] || api.types[entry.type], `${at}: no type "${entry.type}"`);
    if (entry.type === 'enum') {
      assert.ok(entry.values?.length, `${at}: an enum without values`);
      assert.equal(new Set(entry.values).size, entry.values.length, `${at}: a value twice`);
      for (const value of Object.keys(entry.valuesSince ?? {})) assert.ok(entry.values.includes(value), `${at}: valuesSince has ${value}`);
    } else assert.equal(entry.values, undefined, `${at}: values are for an enum`);
    if (entry.pattern) assert.doesNotThrow(() => new RegExp(entry.pattern), at);
    if (entry.min !== undefined && entry.max !== undefined) assert.ok(entry.min <= entry.max, at);
  }
  const visit = (name, path) => {
    assert.ok(!path.includes(name), `${[...path, name].join(' → ')}`);
    for (const [, entry] of entries(api.types[name])) if (api.types[entry.type]) visit(entry.type, [...path, name]);
  };
  for (const name of Object.keys(api.types)) {
    assert.ok(!KINDS[name], `the type "${name}" has the name of a JSON kind`);
    visit(name, []);
  }
});

test('every element and prop says since when, what for, and what it is when left out', () => {
  const props = [
    ...Object.entries(api.common).map(([name, p]) => [`common.${name}`, p]),
    ...Object.entries(api.manifest).map(([name, p]) => [`manifest.${name}`, p]),
    ...Object.entries(api.elements).flatMap(([name, e]) => Object.entries(e.props).map(([prop, p]) => [`${name}.${prop}`, p])),
  ];
  for (const [at, prop] of props) {
    assert.match(prop.since, version, at);
    assert.ok(older(prop.since, api.since) >= 0, at);
    assert.ok(prop.summary, at);
    if (prop.required) {
      assert.ok(!('default' in prop), `${at}: required and with a default`);
      continue;
    }
    assert.ok('default' in prop, `${at}: no default`);
    if (prop.default !== null) assert.equal(wrong(prop.default, prop), null, at);
    for (const byValue of Object.values(prop.defaultBy ?? {})) {
      for (const value of Object.values(byValue)) assert.equal(wrong(value, prop), null, at);
    }
  }
  for (const [name, element] of Object.entries(api.elements)) {
    assert.match(name, /^[A-Z][A-Za-z]+$/);
    // A widget's own code must still reach what JavaScript calls by these names.
    assert.ok(!(name in globalThis) || ['Text', 'Image'].includes(name), `${name} hides JavaScript's own`);
    assert.match(element.since, version, name);
    assert.ok(element.summary, name);
    assert.ok(['none', 'text', 'elements', 'one'].includes(element.children), name);
    assert.ok(!('children' in element.props) && !('key' in element.props), name);
    for (const common of commonOf(element)) {
      assert.ok(api.common[common], `${name}: no common prop "${common}"`);
      assert.ok(!element.props[common], `${name}: "${common}" is both its own and common`);
    }
    for (const other of element.notInside ?? []) assert.ok(api.elements[other], `${name}: notInside ${other}`);
  }
});

test('sizes, limits, colours and text styles are complete', () => {
  assert.equal(api.api, 1);
  assert.ok(older(sdk.version, api.since) >= 0, `sdk.json is at ${sdk.version}, widgets came in ${api.since}`);
  assert.deepEqual(api.manifest.sizes.items.values, Object.keys(api.sizes));
  assert.deepEqual(api.manifest.api.values, [api.api]);
  for (const [name, size] of Object.entries(api.sizes)) {
    for (const side of ['width', 'height']) {
      assert.ok(size.smallest[side] <= size.typical[side] && size.typical[side] <= size.largest[side], `${name} ${side}`);
    }
  }
  for (const [name, limit] of Object.entries(api.limits)) assert.ok(limit.value > 0 && limit.summary, name);
  const { values, colors } = api.types.colorName;
  assert.deepEqual(Object.keys(colors), values);
  for (const [name, pair] of Object.entries({ ...colors, root: api.root.background })) {
    for (const look of ['light', 'dark']) assert.equal(wrong(pair[look], api.types.hexColor), null, `${name} ${look}`);
  }
  assert.deepEqual(Object.keys(api.types.textStyle.points), api.types.textStyle.values);
});

// --- The document ---------------------------------------------------------------------------------

// The document's sections by heading, at any depth, each up to the next heading.
const sections = Object.fromEntries(
  doc.split(/^#{2,3} /m).slice(1).map((part) => [part.slice(0, part.indexOf('\n')).trim(), part.slice(part.indexOf('\n'))]),
);
// A table's rows, by what is in backticks in the first column.
const rows = (text) =>
  Object.fromEntries(
    text.split('\n').filter((line) => /^\| `/.test(line)).map((line) => {
      const cells = line.split(/(?<!\\)\|/).slice(1, -1).map((cell) => cell.trim());
      return [/^`([^`]+)`/.exec(cells[0])[1], cells];
    }),
  );

function sameProps(at, documented, props) {
  assert.deepEqual(Object.keys(documented), Object.keys(props), at);
  for (const [name, prop] of Object.entries(props)) {
    const said = documented[name][2];
    if (prop.required) assert.equal(said, '必填', `${at} ${name}`);
    else if (prop.default !== null) assert.equal(said, `\`${JSON.stringify(prop.default)}\``, `${at} ${name}`);
    else assert.doesNotMatch(said, /`|必填/, `${at} ${name}`);
  }
}

test('the document has every element and prop of the registry, with its default, and no other', () => {
  const documented = Object.keys(sections).filter((name) => /^`[A-Z]\w+`$/.test(name)).map((name) => name.slice(1, -1));
  assert.deepEqual(documented, Object.keys(api.elements));
  for (const [name, element] of Object.entries(api.elements)) sameProps(name, rows(sections[`\`${name}\``]), element.props);
  sameProps('common', rows(sections['通用属性']), api.common);
  sameProps('app.json', rows(sections['app.json 里怎么写']), api.manifest);
  // An element without all the common props names the ones it has.
  for (const [name, element] of Object.entries(api.elements)) {
    const text = sections[`\`${name}\``].split('\n| ')[0];
    if (element.common === true) assert.match(text, /有全部通用属性/, name);
    else for (const common of element.common) assert.ok(text.includes(`\`${common}\``), `${name}: ${common}`);
  }
});

test('the document has every value, size, limit and text style', () => {
  const mentioned = (value) => doc.includes(`\`${value}\``) || doc.includes(`\`"${value}"\``);
  for (const [at, entry] of entries(api)) {
    for (const value of entry.type === 'enum' ? entry.values : []) assert.ok(mentioned(value), `${at}: ${value}`);
  }
  const sizes = rows(sections['尺寸']);
  assert.deepEqual(Object.keys(sizes), Object.keys(api.sizes));
  for (const [name, size] of Object.entries(api.sizes)) {
    assert.deepEqual(sizes[name].slice(1), [size.typical, size.smallest, size.largest].map((s) => `${s.width}×${s.height}`), name);
  }
  const limits = rows(sections['上限和出错']);
  assert.deepEqual(Object.keys(limits), Object.keys(api.limits));
  for (const [name, limit] of Object.entries(api.limits)) {
    const number = limit.value >= 1 << 20 ? `${limit.value >> 20} MB` : name.endsWith('Bytes') ? `${limit.value >> 10} KB` : String(limit.value);
    assert.ok(limits[name][1].includes(number), `${name}: ${number}`);
    assert.equal(limits[name][1].includes('待测'), limit.tentative === true, name);
  }
  // What the app holds itself to (MiniAppWidgetLimits).
  const store = fs.readFileSync(path.join(root, 'app/MiniAppWidgetKit/MiniAppWidgetStore.swift'), 'utf8');
  const swift = (name) => {
    const [, value, shift] = store.match(new RegExp(`static let ${name} = ([\\d.]+)(?: << (\\d+))?`));
    return Number(value) * 2 ** Number(shift ?? 0);
  };
  for (const name of ['loadBytes', 'imageBytes', 'computeSeconds', 'waitSeconds']) assert.equal(swift(name), api.limits[name].value, name);
  assert.equal(swift('moments'), api.limits.redraws.value + 1, 'now, and the later ones');
  for (const [style, points] of Object.entries(api.types.textStyle.points)) {
    assert.match(sections['字号'], new RegExp(`\\| \`${style}\` \\| ${points}\\b`), style);
  }
});

// --- The samples ----------------------------------------------------------------------------------

const sucrase = (() => {
  const context = vm.createContext({});
  vm.runInContext(fs.readFileSync(path.join(root, 'app/DshIOS/MiniApps/Runtime/miniapp-sucrase.js'), 'utf8'), context);
  return context.sucrase;
})();

const Fragment = Symbol('Fragment');
const jsx = (type, props) => ({ element: true, type, props });

// JSX as the app takes it: own components called, fragments and arrays laid flat, nothing for null and booleans.
function flat(child) {
  if (Array.isArray(child)) return child.flatMap(flat);
  if (child === null || child === undefined || typeof child === 'boolean') return [];
  if (child.type === Fragment) return flat(child.props.children);
  if (typeof child.type === 'function') return flat(child.type(child.props));
  return [child];
}

// The elements of a picture, each checked against the registry.
function elements(child, inside = []) {
  const at = [...inside, child.type].join(' > ');
  const element = api.elements[child.type];
  assert.ok(element, `${at}: there is no such element`);
  const { children, ...props } = child.props;
  for (const name in props) if (Object.prototype.toString.call(props[name]) === '[object Date]') props[name] = Number(props[name]);
  assert.equal(wrongProps(props, propsOf(element)), null, at);
  for (const outer of element.notInside ?? []) assert.ok(!inside.includes(outer), `${at}: inside ${outer}`);
  const kids = flat(children);
  if (element.children === 'none') assert.equal(kids.length, 0, `${at} takes no children`);
  if (element.children === 'one') assert.equal(kids.length, 1, `${at} takes one child`);
  if (element.children === 'text') {
    for (const kid of kids) assert.ok(['string', 'number'].includes(typeof kid), `${at} takes text`);
    return [{ type: child.type, props, text: kids.join('') }];
  }
  for (const kid of kids) assert.ok(kid.element, `${at}: ${JSON.stringify(kid)} is not in a Text`);
  return [{ type: child.type, props }, ...kids.flatMap((kid) => elements(kid, [...inside, child.type]))];
}

function open(id, key, data, fetch) {
  const folder = path.join(fixtures, id);
  const manifest = JSON.parse(fs.readFileSync(path.join(folder, 'app.json'), 'utf8'));
  const clock = { now: NOW };
  class Clock extends Date {
    constructor(...args) { super(...(args.length ? args : [clock.now])); }
    static now() { return clock.now; }
  }
  const storage = {
    get: async (name) => (name in data ? structuredClone(data[name]) : null),
    set: async (name, value) => { data[name] = JSON.parse(JSON.stringify(value)); },
    remove: async (name) => { delete data[name]; },
    keys: async () => Object.keys(data).sort(),
  };
  const quiet = () => {};
  const context = vm.createContext({ Date: Clock, fishpocket: { storage }, fetch, console: { log: quiet, warn: quiet, error: quiet } });
  const loaded = {};
  const load = (file) => {
    assert.ok(file.startsWith(folder + path.sep), `${file} is outside the app`);
    if (loaded[file]) return loaded[file].exports;
    const module = (loaded[file] = { exports: {} });
    const source = fs.readFileSync(file, 'utf8');
    if (file.endsWith('.json')) return (module.exports = JSON.parse(source));
    const { code } = sucrase.transform(source, { transforms: ['jsx', 'typescript', 'imports'], jsxRuntime: 'automatic', production: true });
    const require = (name) => {
      if (name === 'react/jsx-runtime') return { jsx, jsxs: jsx, Fragment };
      if (name === 'fishpocket/widget') return Object.fromEntries(Object.keys(api.elements).map((element) => [element, element]));
      assert.match(name, /^\.\.?\//, `${file} imports ${name}`);
      return load(path.resolve(path.dirname(file), name));
    };
    vm.runInContext(`(function (exports, require, module) {${code}\n})`, context, { filename: file })(module.exports, require, module);
    return module.exports;
  };
  const widget = manifest.widgets[key];
  return { manifest, widget, clock, code: load(path.join(folder, widget.file)) };
}

// Runs a widget as the app would and draws it at every size it declares, small and large phones too,
// now and at each later time. The pictures of now, by size.
async function draw(opened) {
  const { code, widget, clock } = opened;
  const data = code.load ? JSON.parse(JSON.stringify((await code.load({ now: NOW })) ?? null)) : null;
  const later = (code.redrawAt?.({ data, now: NOW }) ?? []).map(Number).filter((time) => time > NOW).sort((a, b) => a - b);
  for (const time of later) assert.ok(Number.isFinite(time));
  const midnight = new Date(NOW).setHours(24, 0, 0, 0);
  const pictures = {};
  for (const now of [NOW, ...later.slice(0, api.limits.redraws.value), midnight]) {
    clock.now = now;
    for (const name of widget.sizes) {
      for (const which of ['typical', 'smallest', 'largest']) {
        const [picture, ...more] = flat(code.default({ data, now, size: { name, ...api.sizes[name][which] } }));
        assert.ok(picture?.element && more.length === 0, 'a widget returns one element');
        const all = elements(picture);
        assert.ok(all.length <= api.limits.elements.value, `${all.length} elements`);
        if (now === NOW && which === 'typical') pictures[name] = all;
      }
    }
  }
  clock.now = NOW;
  return pictures;
}

const offline = async () => { throw new TypeError('offline'); };
const rates = async () => ({ ok: true, status: 200, json: async () => ({ rates: { CNY: 7.1, JPY: 150, EUR: 0.85, HKD: 7.8 } }) });
const samples = fs.readdirSync(fixtures).flatMap((id) =>
  Object.keys(JSON.parse(fs.readFileSync(path.join(fixtures, id, 'app.json'), 'utf8')).widgets).map((key) => [id, key]));
const saved = (id) => JSON.parse(fs.readFileSync(path.join(fixtures, id, 'data.json'), 'utf8'));
const texts = (picture) => picture.filter((e) => e.text !== undefined).map((e) => e.text);

test('the samples use every element but Image', async () => {
  const used = new Set();
  for (const [id, key] of samples) {
    for (const element of Object.values(await draw(open(id, key, saved(id), offline))).flat()) used.add(element.type);
  }
  assert.deepEqual(Object.keys(api.elements).filter((name) => !used.has(name)), ['Image']);
});

for (const [id, key] of samples) {
  test(`sample ${id}: keeps to the contract with its data, with none, and after each of its buttons`, async () => {
    const data = saved(id);
    const opened = open(id, key, data, offline);
    const { widget, manifest, code } = opened;
    assert.equal(wrong(key, api.types.widgetKey), null);
    assert.equal(wrongProps(widget, api.manifest), null);
    assert.ok(older(manifest.sdk, api.since) >= 0);
    for (const name of Object.keys(code)) assert.ok(['load', 'actions', 'redrawAt', 'default'].includes(name), `exports ${name}`);

    const pictures = await draw(opened);
    await draw(open(id, key, {}, rates));

    const buttons = Object.values(pictures).flat().filter((e) => e.type === 'Button');
    for (const { props } of buttons) {
      const args = JSON.parse(JSON.stringify(props.args ?? {}));
      assert.ok(JSON.stringify(args).length <= api.limits.argsBytes.value);
      assert.equal(typeof code.actions?.[props.action], 'function', `no action "${props.action}"`);
      await code.actions[props.action]({ args, now: NOW });
      await draw(opened);
    }
    assert.equal(buttons.length === 0, code.actions === undefined);
  });
}

test('what the samples show follows the data and the time', async () => {
  const checkIn = open('check-in', 'month', saved('check-in'), offline);
  assert.ok(texts((await draw(checkIn)).small).includes('7'));
  await checkIn.code.actions.check({ args: {}, now: NOW });
  assert.ok(texts((await draw(checkIn)).small).includes('8'), 'a day more once today is in');

  // `streak` in the shared file asks for `new Date()`: in a picture of tomorrow that is tomorrow.
  checkIn.clock.now = NOW + 2 * 86400000;
  const size = { name: 'small', ...api.sizes.small.typical };
  const [picture] = flat(checkIn.code.default({ data: await checkIn.code.load({}), now: checkIn.clock.now, size }));
  assert.ok(texts(elements(picture)).includes('0'));

  const rate = open('fx-rate', 'rate', saved('fx-rate'), rates);
  assert.ok(texts((await draw(rate)).small).includes('7.1000'), 'the network');
  assert.ok(texts((await draw(open('fx-rate', 'rate', saved('fx-rate'), offline))).small).includes('7.0468'), 'what was saved, without it');
});
