// The widget side of `mini-app check` (skills/mini-apps/scripts/check-widgets.mjs), which runs the
// app's own widget runtime (app/DshIOS/MiniApps/SDK/widget-runtime-1.js): what is right passes, and
// each way of getting it wrong is named. What the contract itself says is in widget-api.test.mjs.
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';

const root = new URL('../../', import.meta.url).pathname;
const script = path.join(root, 'engine/skills/mini-apps/scripts/check.mjs');
const skill = fs.readFileSync(path.join(root, 'engine/skills/mini-apps/references/widgets.md'), 'utf8');
const contract = fs.readFileSync(path.join(root, 'docs/mini-app-widgets.md'), 'utf8');
const api = JSON.parse(fs.readFileSync(path.join(root, 'engine/skills/mini-apps/widget-api.json'), 'utf8'));

const page = 'export default function App() { return <p>x</p>; }\n';
const use = "import { VStack, HStack, ZStack, Spacer, Divider, Text, Timer, Icon, Image, Rectangle, Circle, ProgressView, LineChart, Button, Link } from 'fishpocket/widget';\n";

function check(widget, { manifest = {}, spec = {}, files = {} } = {}) {
  const folder = path.join(fs.mkdtempSync(path.join(os.tmpdir(), 'widgets-')), 'sample');
  const all = {
    'App.jsx': page,
    'app.json': JSON.stringify({ name: '示例', icon: '🧪', color: '#336699', sdk: '1.3', widgets: { today: { api: 1, name: '今天', file: 'widgets/today.jsx', sizes: ['small', 'medium'], ...spec } }, ...manifest }),
    'widgets/today.jsx': widget,
    ...files,
  };
  for (const [name, text] of Object.entries(all)) {
    fs.mkdirSync(path.dirname(path.join(folder, name)), { recursive: true });
    fs.writeFileSync(path.join(folder, name), text);
  }
  const { status, stdout, stderr } = spawnSync(process.execPath, [script, folder], { encoding: 'utf8' });
  fs.rmSync(path.dirname(folder), { recursive: true });
  return { code: status, out: stdout + stderr };
}

const passes = (widget, options) => { const { code, out } = check(widget, options); assert.equal(code, 0, out); return out; };
const fails = (wanted, widget, options) => { const { code, out } = check(widget, options); assert.equal(code, 1, out); assert.match(out, wanted); };
const draws = (jsx) => `${use}export default ({ data, now, size }) => ${jsx};\n`;

test('the examples in the skill and in the contract pass as they are', () => {
  for (const [name, text] of [['references/widgets.md', skill], ['docs/mini-app-widgets.md', contract]]) {
    const [, json] = text.match(/```json\n([\s\S]*?)```/);
    const [, jsx] = text.match(/```jsx\n([\s\S]*?)```/);
    const manifest = JSON.parse(json);
    const { code, out } = check(jsx, { manifest: { icon: '🧪', color: '#336699', ...manifest }, files: {
      'streak.js': 'export const dayKey = (ms) => new Date(ms).toLocaleDateString("sv-SE");\nexport const streak = (log) => Object.keys(log).length;\n',
    } });
    assert.equal(code, 0, `${name}: ${out}`);
    assert.match(out, /1 widget run at every size/, name);
  }
});

test('the skill has every element, prop, value, colour, font and limit', () => {
  const has = (name, at) => assert.ok(skill.includes(`\`${name}\``) || skill.includes(`\`${name} `), `${at}: ${name}`);
  const table = Object.fromEntries([...skill.matchAll(/^\| `(\w+)` \| (.*) \|$/gm)].map(([, name, text]) => [name, text]));
  for (const [name, element] of Object.entries(api.elements)) {
    assert.ok(table[name], name);
    for (const [prop, entry] of Object.entries(element.props)) {
      assert.ok(table[name].includes(`\`${prop}\``), `${name} ${prop}`);
      if (['string', 'number'].includes(typeof entry.default) && name !== 'Timer' && name !== 'Icon') assert.match(table[name], new RegExp(`\`${prop}\`[^;]*?${entry.default}`), `${name} ${prop} ${entry.default}`);
    }
  }
  for (const name of Object.keys(api.common)) has(name, 'common');
  for (const type of ['textStyle', 'weight', 'colorName', 'alignment']) for (const value of api.types[type].values) has(value, type);
  for (const [style, points] of Object.entries(api.types.textStyle.points)) assert.ok(skill.includes(`\`${style}\` ${points}`), style);
  for (const name of Object.keys(api.manifest)) has(name, 'app.json');
  for (const [name, size] of Object.entries(api.sizes)) {
    assert.ok(skill.includes(`| \`${name}\` | ${[size.typical, size.smallest, size.largest].map((s) => `${s.width} × ${s.height}`).join(' | ')} |`), name);
  }
  const { limits } = api;
  assert.match(skill, new RegExp(`${limits.elements.value} elements in a picture, ${limits.depth.value} inside`));
  assert.match(skill, new RegExp(`${limits.loadBytes.value >> 10} KB at most in one run`));
  assert.match(skill, new RegExp(`${limits.dataBytes.value >> 10} KB at most`));
  assert.match(skill, new RegExp(`Pictures of ${limits.imageBytes.value >> 20} MB`));
  assert.match(skill, new RegExp(`At most ${limits.redraws.value} are drawn ahead`));
});

test('an app that shares code, reads JSON and draws from saved data passes', () => {
  const out = passes(`${use}import { total } from '../lib/sum.ts';\nimport goals from '../goals.json';\n
export async function load() { return { sum: total((await fishpocket.storage.get('rows')) ?? []) }; }
export const redrawAt = ({ now }) => [now + 60000, new Date(now + 120000)];
const Row = ({ text }) => <><Text>{text}</Text><Divider /></>;
export default function Widget({ data, now, size }) {
  return <VStack alignment="topLeading">{[1, 2].map((n) => <Row key={n} text={n} />)}{false}{null}<Spacer /><Text border={data.sum > 9 && { color: 'red' }}>{data.sum}/{goals.day}</Text></VStack>;
}\n`, { files: { 'lib/sum.ts': 'export const total = (rows: { n: number }[]): number => rows.reduce((a, r) => a + r.n, 0);\n', 'goals.json': '{"day": 9}', '.data/rows.json': '[{"n":4},{"n":6}]' } });
  assert.match(out, /fishapp:\/\/sample\/__fishapp\/widgets/);
});

test('app.json: what a widget needs, and what it may not say', () => {
  const fine = draws('<Text>x</Text>');
  fails(/widget "today": "api"/, fine, { spec: { api: 2 } });
  fails(/widget "today": needs "name"/, fine, { spec: { name: undefined } });
  fails(/widget "today": "sizes" .*small, medium, large/, fine, { spec: { sizes: ['tiny'] } });
  fails(/widget "today": "sizes" names no size/, fine, { spec: { sizes: [] } });
  fails(/widget "today": "refresh"/, fine, { spec: { refresh: 1 } });
  fails(/widget "today": has no "every"/, fine, { spec: { every: 30 } });
  fails(/widgets\/none\.jsx: does not exist/, fine, { spec: { file: 'widgets/none.jsx' } });
  fails(/widget "Today": its key/, fine, { manifest: { widgets: { Today: { api: 1, name: 'x', file: 'widgets/today.jsx', sizes: ['small'] } } } });
  fails(/widgets need SDK 1\.3, but app\.json says "sdk": "1\.2"/, fine, { manifest: { sdk: '1.2' } });
  fails(/has widgets but no "sdk"/, fine, { manifest: { sdk: undefined } });
  const { out } = check(fine, { manifest: { sdk: '9.9' } });
  assert.match(out, /newer than this Fish Pocket/);
  assert.doesNotMatch(out, /no "sdk"/);
});

test('elements, props and values that do not exist are named, with what does', () => {
  fails(/<Grid> does not exist\. There are: VStack, /, `import { Grid } from 'fishpocket/widget';\nexport default () => <Grid />;\n`);
  fails(/<Text> has no "fontSize"\. It has: font, /, draws('<Text fontSize={12}>x</Text>'));
  fails(/<Text color="teel"> should be a colour name/, draws('<Text color="teel">x</Text>'));
  fails(/<Text font=\{200\}> should be one of largeTitle.*a number from 8 to 120/s, draws('<Text font={200}>x</Text>'));
  fails(/<Icon> needs "name"/, draws('<VStack><Icon /><Text>x</Text></VStack>'));
  fails(/iOS 17 has no symbol of that name/, draws('<Icon name="no.such.symbol" />'));
  fails(/<Image src="images\/cat\.png">: the app's folder has no such file/, draws('<Image src="images/cat.png" />'));
  fails(/<Text border=.*"width" should be a number from 0 to 50/, draws('<Text border={{ color: "red", width: 99 }}>x</Text>'));
  fails(/<Text color=.*"dark" should be a colour name/, draws('<Text color={{ light: "red", dark: "rad" }}>x</Text>'));
  fails(/<Text padding=.*has no "top" \(it has horizontal, vertical\)/, draws('<Text padding={{ top: 4 }}>x</Text>'));
  fails(/text "loose" straight inside <VStack>: put it in <Text>/, draws('<VStack>loose</VStack>'));
  fails(/<Button> inside <Link>/, `${use}export const actions = { go() {} };\nexport default () => <Link to="#/a"><VStack><Button action="go"><Text>x</Text></Button></VStack></Link>;\n`);
  fails(/<Link to="javascript:1"> should be/, draws('<Link to="javascript:1"><Text>x</Text></Link>'));
});

test('a file that is not a widget is told what it should be', () => {
  fails(/default/, `${use}export const Widget = () => <Text>x</Text>;\n`);
  fails(/cannot be async/, `${use}export default async () => <Text>x</Text>;\n`);
  fails(/drew nothing: return one element/, draws('null'));
  fails(/exports "title"/, `${use}export const title = 1;\nexport default () => <Text>x</Text>;\n`);
  fails(/"react" cannot be used in a widget/, "import { useState } from 'react';\nexport default () => { useState(0); return null; };\n");
  fails(/widgets\/today\.jsx: .*(?:Unexpected|Expected|token|JSX)/i, 'export default () => <Text>;\n');
  fails(/fishpocket\.vibrate\.short does not work in a widget/, `${use}export const actions = { async go() { await fishpocket.vibrate.short(); } };\nexport default () => <Button action="go"><Text>x</Text></Button>;\n`);
});

test('errors name the file and the line the agent wrote', () => {
  fails(/lib\/sum\.js:3\)/, `${use}import { total } from '../lib/sum.js';\nexport default () => <Text>{total(null)}</Text>;\n`, { files: { 'lib/sum.js': '// sums\nexport const total = (rows) =>\n  rows.length;\n' } });
  fails(/widgets\/today\.jsx:4\)/, `${use}export default ({ data }) => (\n  <VStack>\n    <Text>{data.rows.length}</Text>\n  </VStack>\n);\n`);
});

test('actions: each button is tapped, and the picture drawn after it', () => {
  fails(/<Button action="add">: the file exports no such action \(it has remove\)/, `${use}export const actions = { remove() {} };\nexport default () => <Button action="add"><Text>x</Text></Button>;\n`);
  fails(/action go\(\{"id":3\}\): no such row/, `${use}export const actions = { async go({ args }) { if (args.id === 3) throw new Error('no such row'); } };\nexport default () => <Button action="go" args={{ id: 3 }}><Text>x</Text></Button>;\n`);
  // Right until the button saves something the picture does not expect.
  fails(/after tapping go/, `${use}export async function load() { return fishpocket.storage.get('rows'); }
export const actions = { async go() { await fishpocket.storage.set('rows', 'oops'); } };
export default ({ data }) => <VStack>{typeof data === 'string' ? <Text size={1}>x</Text> : <Button action="go"><Text>x</Text></Button>}</VStack>;\n`);
});

test('what only goes wrong with nothing saved, or later, is found too', () => {
  fails(/with nothing saved yet|is not an object|Cannot read/, `${use}export async function load() { return fishpocket.storage.get('day'); }\nexport default ({ data }) => <Text>{data.name}</Text>;\n`, { files: { '.data/day.json': '{"name":"x"}' } });
  fails(/Cannot read|is not an object/, `${use}export const redrawAt = ({ now }) => [now + 3600000];\nlet first;\nexport default ({ now }) => { first ??= now; return <Text>{now > first ? null.x : 'now'}</Text>; };\n`);
  fails(/redrawAt: should return an array of times: it cannot be async/, `${use}export async function redrawAt() { return []; }\nexport default () => <Text>x</Text>;\n`);
});

test('the limits', () => {
  fails(/more than 200 elements/, draws('<VStack>{Array.from({ length: 201 }, (_, i) => <Text>{i}</Text>)}</VStack>'));
  fails(/more than 32 deep/, `${use}const Deep = ({ n }) => n ? <VStack><Deep n={n - 1} /></VStack> : <Text>x</Text>;\nexport default () => <Deep n={40} />;\n`);
  fails(/load returns \d+ KB: at most 128/, `${use}export const load = async () => 'x'.repeat(200000);\nexport default () => <Text>x</Text>;\n`);
  fails(/can read at most 512 KB/, `${use}export const load = async () => (await fishpocket.storage.get('rows')).length;\nexport default ({ data }) => <Text>{data}</Text>;\n`, { files: { '.data/rows.json': JSON.stringify('x'.repeat(600000)) } });
  fails(/without a pause: is there a loop that never ends/, draws('{}').replace('=> {}', '=> { while (true); }'));
  fails(/args larger than 1024 bytes/, `${use}export const actions = { go() {} };\nexport default () => <Button action="go" args={{ text: 'x'.repeat(2000) }}><Text>x</Text></Button>;\n`);
});

test('what came after the version the app asks for does not exist for it', async () => {
  const { Widget, contract: registry } = await import('../skills/mini-apps/scripts/check-widgets.mjs');
  const before = JSON.stringify(registry);
  registry.elements.Text.props.glow = { since: '1.4', type: 'number', summary: 'Made up for this test.' };
  registry.types.weight.values.push('heavy');
  registry.types.weight.valuesSince = { heavy: '1.4' };
  registry.elements.Chart = { since: '1.4', children: 'none', props: {}, common: [] };
  try {
    const code = `__widget.define({ 'w.js': function (module, exports, require) { var w = require('fishpocket/widget'), jsx = require('fishpocket/widget/jsx-runtime').jsx;
      exports.default = function () { return jsx(w.VStack, { children: [jsx(w.Text, { glow: 1, weight: 'heavy', children: 'x' }), jsx(w.Chart, {})] }); }; } }, 'w.js');`;
    const size = { name: 'small', width: 126, height: 126 };
    const old = await new Widget(code, { sdk: '1.3' }).draw('null', size, Date.now());
    assert.deepEqual(old.problems.map((problem) => problem.match(/glow|heavy|Chart/)?.[0]), ['glow', 'heavy', 'Chart']);
    assert.deepEqual([old.tree.c.length, old.tree.c[0].p.glow, old.tree.c[0].p.weight], [1, undefined, 'regular'], 'drawn as if it were not written');
    const later = await new Widget(code, { sdk: '1.4' }).draw('null', size, Date.now());
    assert.deepEqual([later.problems, later.tree.c.length, later.tree.c[0].p.glow, later.tree.c[0].p.weight], [[], 2, 1, 'heavy']);
  } finally {
    Object.assign(registry, JSON.parse(before));
  }
});

test('in a picture the time is the moment it is for', async () => {
  const { Widget } = await import('../skills/mini-apps/scripts/check-widgets.mjs');
  const code = `__widget.define({ 'w.js': function (module, exports, require) { var w = require('fishpocket/widget'), jsx = require('fishpocket/widget/jsx-runtime').jsx;
    exports.redrawAt = function (o) { return [o.now + 5000, o.now + 5000, o.now - 1, new Date(o.now + 3000), NaN]; };
    exports.default = function (o) { var d = new Date(); return jsx(w.Text, { children: [d.getTime() === o.now, Date.now() === o.now, d instanceof Date, new Date(5).getTime(), Date.UTC(1970, 0, 1)].join() }); }; } }, 'w.js');`;
  const widget = new Widget(code);
  const now = new Date(2026, 11, 18, 10).getTime();
  const picture = await widget.draw('null', { name: 'small', width: 126, height: 126 }, now + 86400000);
  assert.equal(picture.tree.t, 'true,true,true,5,0');
  const midnight = new Date(2026, 11, 19).getTime();
  assert.deepEqual((await widget.moments('null', now)).times, [now + 3000, now + 5000, midnight], 'in order, once each, none past, and midnight always');
});

test('a line chart takes numbers and gaps, and says which value is none', () => {
  passes(draws('<LineChart values={[1, null, 2.5, undefined, -3]} min={0} fillColor="#0088FF33" />'));
  passes(draws('<LineChart values={[]} />'));
  fails(/<LineChart values=\{.*\}> \[1\] is "2" and should be a number/, draws('<LineChart values={[1, "2"]} />'));
  fails(/<LineChart> needs "values"/, draws('<LineChart />'));
  fails(/should be Up to 400 numbers/, draws('<LineChart values={Array.from({ length: 401 }, (_, i) => i)} />'));
});
