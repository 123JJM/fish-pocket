// A program linked into the app (Python, ffmpeg) and whoever reads what it writes.
// A development machine links none, so a real process stands in for Python's binding
// here: the engine reads that process's pipes, as it reads the pipes native/python
// hands it, under descriptor numbers made up for them. What child-process.mjs does
// with a linked program's streams, exit and signals is the thing tested.
import realChildProcess from 'node:child_process';
import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import net from 'node:net';
import os from 'node:os';
import path from 'node:path';
import { Writable } from 'node:stream';

// Node's own spawn: the emulation replaces it on this same object.
const realSpawn = realChildProcess.spawn;
// Python keeps its placeholder executable and certificates under the home directory (python/index.mjs).
const home = fs.realpathSync(fs.mkdtempSync(path.join(os.tmpdir(), 'dsh-ios-native-')));
process.env.HOME = home;
test.after(() => fs.rmSync(home, { recursive: true, force: true }));

/** What `python3 -c <name>` runs here. */
const programs = {
  lines: 'for (let i = 0; i < 20; i++) console.log("x".repeat(19990) + String(i).padStart(9));',
  small: 'console.log("o".repeat(30000)); console.error("e".repeat(30000));',
  ticks: 'setInterval(() => console.log("tick"), 20);',
};
const pipes = new Map();
const processes = new Map();
let descriptor = 9000;
// The binding as native-process.mjs describes it: spawn(spec, onExit) gives descriptors, kill(pid, signal) signals.
const python = {
  configure() {},
  spawn(spec, onExit) {
    const real = realSpawn(process.execPath, ['-e', programs[spec.argv.at(-1)]], { stdio: ['pipe', 'pipe', 'pipe'] });
    const ends = { pid: real.pid };
    for (const name of ['stdin', 'stdout', 'stderr']) {
      ends[name] = descriptor++;
      pipes.set(ends[name], real[name]);
    }
    processes.set(real.pid, real);
    real.on('exit', (code, signal) => onExit(code, signal === null ? null : os.constants.signals[signal]));
    return ends;
  },
  kill(pid, signal) { return processes.get(pid).kill(signal); },
};
const linked = process._linkedBinding;
process._linkedBinding = (name) => (name === 'dsh_python' ? python : linked.call(process, name));
// native-process.mjs makes a socket of each descriptor: for the numbers above, the real process's pipe.
// A function, as Node itself calls net.Socket without `new`.
const Socket = net.Socket;
net.Socket = function (options) { return pipes.get(options?.fd) ?? new Socket(options); };
net.Socket.prototype = Socket.prototype;

const { installChildProcess } = await import('../runtime/child-process.mjs');
installChildProcess();
const cp = (await import('node:child_process')).default;

/** How a child ended: its 'close'. One still there after 20 s is killed. */
function closes(child) {
  return new Promise((resolve) => {
    const timer = setTimeout(() => child.kill('SIGKILL'), 20000);
    child.on('close', (code, signal) => { clearTimeout(timer); resolve(signal ?? code); });
  });
}

// The program has exited when the last of what it wrote is in its pipe, and a slow
// reader has several chunks to go then: its stream ends when it has read them, not a
// moment after the exit.
test('a reader slower than a linked program gets all the program wrote', async () => {
  const child = cp.spawn('python3', ['-c', 'lines'], { cwd: home, stdio: ['ignore', 'pipe', 'pipe'] });
  const read = { bytes: 0, end: '' };
  const reader = new Writable({
    write(chunk, _encoding, callback) {
      read.bytes += chunk.length;
      read.end = (read.end + chunk).slice(-10);
      setTimeout(callback, 150);
    },
  });
  child.stdout.pipe(reader);
  child.stderr.resume();
  assert.equal(await closes(child), 0);
  await new Promise((resolve) => (reader.writableFinished ? resolve() : reader.on('finish', resolve)));
  assert.deepEqual(read, { bytes: 400000, end: '       19\n' });
});

test("a linked program's 'exit' comes without a reader, and its 'close' when its streams have ended", async () => {
  {
    const child = cp.spawn('python3', ['-c', 'small'], { cwd: home });
    const seen = [];
    child.on('exit', () => seen.push('exit'));
    child.stdout.on('end', () => seen.push('stdout ended'));
    child.stderr.on('end', () => seen.push('stderr ended'));
    child.on('close', () => seen.push('close'));
    assert.equal(await closes(child), 0);
    assert.deepEqual([seen[0], seen.slice(1, 3).sort(), seen[3]], ['exit', ['stderr ended', 'stdout ended'], 'close']);
  }
  {
    const child = cp.spawn('python3', ['-c', 'small'], { cwd: home });
    const read = { stdout: 0, stderr: 0 };
    child.on('exit', () => {
      for (const name of ['stdout', 'stderr']) child[name].on('data', (chunk) => { read[name] += chunk.length; });
    });
    assert.equal(await closes(child), 0);
    assert.deepEqual(read, { stdout: 30001, stderr: 30001 });
  }
});

test("a linked program's output to a descriptor is in the file when it has exited, and a signal ends one that still prints", async () => {
  const target = path.join(home, 'out.txt');
  const fd = fs.openSync(target, 'w');
  const toFile = cp.spawn('python3', ['-c', 'lines'], { cwd: home, stdio: ['ignore', fd, 'pipe'] });
  fs.closeSync(fd);
  assert.equal(await new Promise((resolve) => toFile.on('exit', resolve)), 0);
  assert.equal(fs.statSync(target).size, 400000);

  const printing = cp.spawn('python3', ['-c', 'ticks'], { cwd: home });
  let ticks = '';
  printing.stdout.on('data', (chunk) => {
    ticks += chunk;
    if (ticks.length >= 15) printing.kill();
  });
  assert.equal(await closes(printing), 'SIGTERM');
});
