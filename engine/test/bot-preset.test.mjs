// The bot preset (ios.patch.yml) is the standard preset with its persona line
// changed, for Bots (#340). Its other rows are a copy of standard's, so this
// composes the real profile with the overlay, as `dsh web` does, and fails as
// soon as a DSH upgrade changes standard: copy the change into preset-bot.
import test from 'node:test';
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import YAML from 'yaml';

const engine = path.dirname(path.dirname(fileURLToPath(import.meta.url)));
const bin = path.join(engine, 'node_modules/@deepseek-ai/dsh/lib/bin.js');
const overlay = path.join(engine, 'ios.patch.yml');

function composed(t) {
  const home = fs.mkdtempSync(path.join(os.tmpdir(), 'dsh-bot-preset-'));
  t.after(() => fs.rmSync(home, { recursive: true, force: true }));
  const run = spawnSync(process.execPath, [bin, 'web', '--patch', overlay, '--dump-config'], {
    encoding: 'utf8',
    env: { ...process.env, DSH_HOME: home, DSH_IOS_DOCUMENTS: home },
  });
  assert.equal(run.status, 0, run.stderr);
  return YAML.parse(run.stdout, { customTags: [{ tag: '!!js', resolve: (source) => source }] });
}

test('the bot preset is standard with its own persona', (t) => {
  const rows = composed(t);
  const standard = rows.find((row) => row.id === 'preset-standard');
  const bot = rows.find((row) => row.id === 'preset-bot');
  assert.ok(standard, 'preset-standard is in the composed profile');
  assert.ok(bot, 'preset-bot is in the composed profile');
  assert.equal(bot.name, '@deepseek-ai/dsh-agent-preset');
  assert.equal(bot.config.id, 'bot');

  const persona = bot.config.plugins.find((row) => row.id === 'persona');
  assert.equal(persona.name, '@deepseek-ai/dsh-persona');
  // DS Bot refuses a preset whose persona replaces the Bot's own prompt.
  assert.notEqual(persona.config.complete, true);
  assert.doesNotMatch(persona.config.prefix, /coding/i);
  // One prefix for every Bot and every model: Bots keep sharing one cached prompt prefix.
  assert.doesNotMatch(persona.config.prefix, /\{\{/);

  const withoutPersona = (plugins) => plugins.map((row) => (row.id === 'persona' ? { ...row, config: undefined } : row));
  assert.deepEqual(withoutPersona(bot.config.plugins), withoutPersona(standard.config.plugins),
    'preset-bot differs from preset-standard only in its persona: copy standard\'s change into ios.patch.yml');

  // Listed after the chat preset, before PTC.
  const orders = Object.fromEntries(rows
    .filter((row) => row.name === '@deepseek-ai/dsh-agent-preset')
    .map((row) => [row.config.id, row.config.order]));
  assert.ok(orders.bot > orders.chat && orders.bot < orders.ptc, JSON.stringify(orders));
});
