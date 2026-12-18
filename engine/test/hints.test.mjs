// The one line of advice after a failure that a desktop habit runs into here (runtime/hints.mjs).
// The error texts are the ones the app's shell, FFmpeg and pip printed in real conversations.
import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import { PassThrough } from 'node:stream';
import { ffmpegHint, missingCommandHint, pipHint, runsPip, withHint, withMissingCommandHint } from '../runtime/hints.mjs';
import { execShell } from '../runtime/shell-pool.mjs';

const skill = fs.readFileSync(new URL('../skills/ios-environment/SKILL.md', import.meta.url), 'utf8');
const oneLine = (hint) => { assert.match(hint, /^hint: [^\n]+\n$/); assert.ok(hint.length < 260, `${hint.length} characters`); };

test('npm and its kin: the shell says to use pnpm, once', () => {
  for (const name of ['npm', 'npx', 'yarn', 'corepack']) {
    const hint = missingCommandHint(`bash: ${name}: command not found\n`);
    oneLine(hint);
    assert.match(hint, new RegExp(`^hint: ${name} is not in this app's shell\\. Use pnpm`));
    assert.match(hint, /Do not run pnpm init/);
  }
  oneLine(missingCommandHint('/bin/node\nbash: npm: command not found\nbash: npx: command not found\n'));
  // Other missing commands, and a file that only has npm in its name, get nothing.
  assert.equal(missingCommandHint('bash: uname: command not found\n'), '');
  assert.equal(missingCommandHint('cat: npm-debug.log: No such file or directory\n'), '');
  assert.equal(missingCommandHint(''), '');
});

test('the hint agrees with the skill\'s table of what is missing', () => {
  assert.match(skill, /\| `npm`, `npx`, `yarn`, `corepack` \| `pnpm`, `pnpx` \|/);
  assert.match(skill, /Do not run `pnpm init`/);
});

test('a shell line that failed for want of npm gets the hint after what it printed', async () => {
  const result = await execShell(undefined, 'echo before; npm --version', { cwd: '/tmp' });
  assert.equal(result.exitCode, 127);
  assert.equal(result.stdout, 'before\n');
  const lines = result.stderr.trimEnd().split('\n');
  assert.match(lines.at(-2), /npm: command not found$/);
  assert.match(lines.at(-1), /^hint: npm is not in this app's shell/);
});

test('a script that looked for npm and went on is told too; other lines are left as they were', async () => {
  // `which node npm; node -v; npm -v; ls` ends well, and whoever reads it still needs the hint.
  const went = await execShell(undefined, 'npm -v; echo after', { cwd: '/tmp' });
  assert.equal(went.exitCode, 0);
  assert.match(went.stderr, /npm: command not found\nhint: npm is not in this app's shell/);
  const fine = { stdout: 'x\n', stderr: '', exitCode: 0 };
  assert.equal(withMissingCommandHint(fine), fine);
  const other = await execShell(undefined, 'ls /no/such/place', { cwd: '/tmp' });
  assert.doesNotMatch(other.stderr, /hint:/);
});

test('ffmpeg: an encoder it does not have, and the one that does the job here', () => {
  const lame = ffmpegHint("[aost#0:0 @ 0x702fb69e00] Unknown encoder 'libmp3lame'\n[aost#0:0 @ 0x702fb69e00] Error selecting an encoder\nError opening output file /tmp/tone.mp3.\nError opening output files: Encoder not found\n");
  oneLine(lame);
  assert.match(lame, /no MP3 encoder and none can be added.*pure-JavaScript or pure-Python.*-c:a aac out\.m4a/);
  // No codec named, an .mp3 or .webm asked for.
  assert.equal(ffmpegHint('[aost#0:0 @ 0x1] Automatic encoder selection failed Default encoder for format mp3 (codec mp3) is probably disabled. Please choose an encoder manually.\n'), lame);
  assert.match(ffmpegHint('Default encoder for format webm (codec vp9) is probably disabled.'), /no \.webm.*h264_videotoolbox/);
  for (const name of ['libx264', 'libx265']) {
    const hint = ffmpegHint(`[vost#0:0 @ 0x1] Unknown encoder '${name}'\n`);
    oneLine(hint);
    assert.match(hint, /-c:v h264_videotoolbox -b:v 4M \(or hevc_videotoolbox\).*-crf and -preset do not apply/);
  }
  const other = ffmpegHint("Unknown encoder 'libtheora'\n");
  oneLine(other);
  assert.match(other, /has no 'libtheora' encoder.*aac, flac, alac or pcm_s16le/);
  // Any other failure is FFmpeg's own to explain.
  assert.equal(ffmpegHint('/tmp/in.wav: No such file or directory\n'), '');
});

test('the ffmpeg hints say what the skill says', () => {
  assert.match(skill, /-c:v h264_videotoolbox -b:v 4M/);
  assert.match(skill, /`\.webm` and `\.mp3` cannot be written/);
});

test('pip: a package that needs a compiler, and one with no build for here', () => {
  const build = pipHint("ERROR: Failed building wheel for cmake\nFailed to build cmake\nerror: failed-wheel-build-for-install\nERROR: Failed to build 'matplotlib' when installing backend dependencies for matplotlib\n");
  oneLine(build);
  assert.match(build, /needs compiled code.*cannot be installed here.*pure-Python/);
  const none = pipHint('ERROR: Could not find a version that satisfies the requirement torch (from versions: none)\nERROR: No matching distribution found for torch\n');
  oneLine(none);
  assert.match(none, /if the name is right.*only compiled builds/);
  // A version that does not exist, or no network: pip's own words are enough.
  assert.equal(pipHint('ERROR: Could not find a version that satisfies the requirement requests==99 (from versions: 2.31.0, 2.32.0)\n'), '');
  assert.equal(pipHint("WARNING: Retrying after connection broken by 'NewConnectionError'\n"), '');
});

test('which Python runs are pip', () => {
  assert.ok(runsPip(['pip', '-m', 'pip', 'install', 'x']));
  assert.ok(runsPip(['python3', '-m', 'pip', 'install', 'x']));
  assert.ok(runsPip(['/tmp/venv/bin/pip3', '-c', 'code', '/tmp/venv/bin/pip3', 'install', 'x']));
  assert.ok(!runsPip(['python3', 'pip_helper.py']));
  assert.ok(!runsPip(['python3', '-c', 'print("pip")']));
});

/** A process as native-process.mjs hands one out, written to and ended by the test. */
function fakeChild() {
  let settle;
  const child = { pid: 1, stdin: new PassThrough(), stdout: new PassThrough(), stderr: new PassThrough(), exited: new Promise((resolve) => { settle = resolve; }), kill: () => true };
  return { child, exit: (code) => { child.stdout.end(); child.stderr.end(); settle({ code, signal: null }); } };
}

const read = (stream) => new Promise((resolve) => { let text = ''; stream.setEncoding('utf8').on('data', (chunk) => { text += chunk; }).on('end', () => resolve(text)); });

test('a process that failed says the hint last on its stderr, and nothing else changes', async () => {
  const { child, exit } = fakeChild();
  const hinted = withHint(child, ffmpegHint);
  assert.equal(hinted.stdout, child.stdout);
  assert.equal(hinted.kill, child.kill);
  const [out, err] = [read(hinted.stdout), read(hinted.stderr)];
  child.stdout.write('frame=1\n');
  child.stderr.write("Unknown encoder 'libmp3lame'\n");
  child.stderr.write('Error opening output files: Encoder not found\n');
  exit(8);
  assert.deepEqual(await hinted.exited, { code: 8, signal: null });
  assert.equal(await out, 'frame=1\n');
  const lines = (await err).trimEnd().split('\n');
  assert.equal(lines.length, 3);
  assert.equal(lines[1], 'Error opening output files: Encoder not found');
  assert.match(lines[2], /^hint: this FFmpeg has no MP3 encoder/);
});

test('a process that succeeded, or was stopped, says nothing more', async () => {
  for (const code of [0, null]) {
    const { child, exit } = fakeChild();
    const hinted = withHint(child, ffmpegHint);
    const err = read(hinted.stderr);
    child.stderr.write("Unknown encoder 'libmp3lame'\n");
    exit(code);
    await hinted.exited;
    assert.equal(await err, "Unknown encoder 'libmp3lame'\n");
  }
});

test('pip is heard on both streams, and both still end', async () => {
  const { child, exit } = fakeChild();
  const hinted = withHint(child, pipHint, { both: true });
  const [out, err] = [read(hinted.stdout), read(hinted.stderr)];
  child.stdout.write('Collecting matplotlib\n  ERROR: Failed building wheel for cmake\n');
  child.stderr.write('error: failed-wheel-build-for-install\n');
  exit(1);
  await hinted.exited;
  assert.equal(await out, 'Collecting matplotlib\n  ERROR: Failed building wheel for cmake\n');
  assert.match(await err, /^error: failed-wheel-build-for-install\nhint: this package needs compiled code[^\n]+\n$/);
});

test('a hint that throws costs nothing', async () => {
  const { child, exit } = fakeChild();
  const hinted = withHint(child, () => { throw new Error('no'); });
  const err = read(hinted.stderr);
  child.stderr.write('boom\n');
  exit(1);
  assert.deepEqual(await hinted.exited, { code: 1, signal: null });
  assert.equal(await err, 'boom\n');
});
