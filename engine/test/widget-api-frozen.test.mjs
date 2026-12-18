// The widget contract was frozen on 2026-12-18 (docs/mini-app-widgets.md): widgets people have on
// their home screens were written to it, and nobody will go back to change them. fixtures/
// widget-api-1-frozen.json is the registry as it was that day. Whatever it says must still hold in
// skills/mini-apps/widget-api.json: things may be added, limits and ranges may be widened, and
// wording may be improved. Nothing else may change within `api: 1`.
//
// When this fails, the change is not allowed as it stands. Add a new element, prop or value beside
// the old one instead (with its `since`), or it is work for `api: 2`. Do not edit the frozen file to
// make it pass: adding to it is right only for what a later SDK version has shipped.
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';

const root = new URL('../../', import.meta.url).pathname;
const read = (file) => fs.readFileSync(path.join(root, file), 'utf8');
const frozen = JSON.parse(read('engine/test/fixtures/widget-api-1-frozen.json'));
const api = JSON.parse(read('engine/skills/mini-apps/widget-api.json'));

/** Words for the reader, not part of what a widget is written against. */
const PROSE = new Set(['$comment', 'summary']);
/** How large each size is on the devices of the day: measured, and remeasured when devices change. */
const MEASURED = new Set(['typical', 'smallest', 'largest']);

/**
 * Every way `now` breaks what `then` promised, as lines of text.
 * @param {string} at where in the registry, for the message
 */
function broken(then, now, at, found = []) {
  const key = at.split('.').at(-1);
  if (PROSE.has(key) || (MEASURED.has(key) && at.startsWith('sizes.'))) return found;
  if (now === undefined) return [...found, `${at} is gone`];
  if (Array.isArray(then)) {
    if (!Array.isArray(now)) return [...found, `${at} is no longer a list`];
    // The order of the box's steps is the contract itself; any other list (an enum's values, the
    // children an element takes) may grow.
    if (key === 'boxOrder') return JSON.stringify(then) === JSON.stringify(now) ? found : [...found, `${at} changed`];
    const have = new Set(now.map((item) => JSON.stringify(item)));
    return [...found, ...then.filter((item) => !have.has(JSON.stringify(item))).map((item) => `${at} lost ${JSON.stringify(item)}`)];
  }
  if (then !== null && typeof then === 'object') {
    if (now === null || typeof now !== 'object' || Array.isArray(now)) return [...found, `${at} is no longer an object`];
    return Object.keys(then).reduce((all, name) => broken(then[name], now[name], at ? `${at}.${name}` : name, all), found);
  }
  // A limit, and the most a number may be: only ever larger. The least it may be: only ever smaller.
  if (typeof then === 'number' && typeof now === 'number') {
    if ((key === 'value' && at.startsWith('limits.')) || key === 'max') return now >= then ? found : [...found, `${at} was ${then} and is now tighter: ${now}`];
    if (key === 'min') return now <= then ? found : [...found, `${at} was ${then} and is now tighter: ${now}`];
  }
  return then === now ? found : [...found, `${at} was ${JSON.stringify(then)} and is now ${JSON.stringify(now)}`];
}

test('everything the frozen registry says still holds', () => {
  assert.equal(frozen.api, 1);
  assert.deepEqual(broken(frozen, api, ''), []);
});

test('the check itself notices each kind of change', () => {
  const changed = (change) => { const copy = structuredClone(frozen); change(copy); return broken(frozen, copy, ''); };
  // Allowed: more of things, looser limits, other words, the sizes measured again.
  assert.deepEqual(changed((a) => { a.elements.BarChart = { since: '1.4', props: {} }; }), []);
  assert.deepEqual(changed((a) => { a.elements.Text.props.underline = { since: '1.4', type: 'boolean', default: false }; }), []);
  assert.deepEqual(changed((a) => { a.types.colorName.values.push('magenta'); }), []);
  assert.deepEqual(changed((a) => { a.limits.elements.value += 100; a.elements.Text.props.lineLimit.max += 10; }), []);
  assert.deepEqual(changed((a) => { a.elements.Text.summary = 'Other words.'; a.sizes.small.typical.width += 4; }), []);
  // Not allowed.
  assert.equal(changed((a) => { delete a.elements.Divider; }).length, 1);
  assert.equal(changed((a) => { delete a.elements.Text.props.weight; }).length, 1);
  assert.equal(changed((a) => { a.elements.Text.props.lineLimit.default = 2; }).length, 1);
  assert.equal(changed((a) => { a.types.colorName.values.shift(); }).length, 1);
  assert.equal(changed((a) => { a.types.colorName.colors.red.light = '#FF0000'; }).length, 1);
  assert.equal(changed((a) => { a.limits.waitSeconds.value -= 1; }).length, 1);
  assert.equal(changed((a) => { a.elements.Text.props.lineLimit.max -= 1; }).length, 1);
  assert.equal(changed((a) => { a.boxOrder.reverse(); }).length, 1);
  assert.equal(changed((a) => { a.root.background.dark = '#000000'; }).length, 1);
  assert.equal(changed((a) => { delete a.sizes.large; }).length, 1);
  assert.equal(changed((a) => { a.elements.Text.props.font.since = '1.4'; }).length, 1);
});

test('the names the home screen keeps widgets by are the ones that shipped', () => {
  // Rename the extension or its kind and a placed widget stays on its old picture for good; rename
  // the choice's parameter and what the person picked is lost; rename the button's intent or its
  // parameters and a picture drawn before an update can no longer be tapped.
  assert.match(read('app/project.yml'), /PRODUCT_BUNDLE_IDENTIFIER: \$\(DSH_BUNDLE_ID\)\.MiniAppWidgets$/m);
  assert.match(read('app/MiniAppWidgetKit/MiniAppWidgetStore.swift'), /static let kind = "MiniAppWidget"$/m);
  const choice = read('app/MiniAppWidgets/MiniAppWidgetIntents.swift');
  assert.match(choice, /struct MiniAppWidgetChoice: WidgetConfigurationIntent \{[\s\S]*?@Parameter\(title: [^)]*\)\s*var widget: MiniAppWidgetEntity\?/);
  const action = read('app/MiniAppWidgetKit/MiniAppWidgetAction.swift');
  assert.match(action, /struct MiniAppWidgetAction: AppIntent \{/);
  for (const name of ['widget', 'action', 'args']) assert.match(action, new RegExp(`@Parameter\\(title: [^)]*\\) var ${name}: String$`, 'm'), name);
});
