// Start an emulated Node child (see worker-main.mjs) from a node-style argv.
import { Duplex, PassThrough, Writable } from 'node:stream';
import { BroadcastChannel, Worker } from 'node:worker_threads';
import { createRequire } from 'node:module';
import { randomUUID } from 'node:crypto';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { parseEnv } from 'node:util';
import v8 from 'node:v8';
import { PRELOAD } from './real-paths.mjs';

const require = createRequire(import.meta.url);
const MAIN = new URL('./worker-main.mjs', import.meta.url);
const { CHANNEL } = require('./self-signal.cjs');

/** Children started from this thread, by the token their threads carry: what ends each with a signal it sent itself. */
const children = new Map();
let channel;
function onSignalFromItself(token, end) {
  if (!channel) {
    channel = new BroadcastChannel(CHANNEL);
    channel.onmessage = ({ data }) => children.get(data?.process)?.(data.signal);
    channel.unref();
  }
  children.set(token, end);
}

/** Package-manager CLIs that are JavaScript and therefore runnable as Node children. */
// pnpm exports only its package.json, which locates the package directory.
const pnpmBin = (name) => path.join(path.dirname(require.resolve('pnpm')), 'bin', name);
export const NODE_CLIS = {
  pnpm: () => pnpmBin('pnpm.mjs'),
  pnpx: () => pnpmBin('pnpx.mjs'),
};

/**
 * The options a child's thread takes as Node itself does: they go to its Worker
 * as `execArgv`. A Worker accepts only what belongs to one thread, and throws on
 * a V8 or process-wide option, so this is the list of the ones seen to work
 * there, never the whole argv. An option that names a file is not among them: a
 * Worker would look for it from the app's working directory, not the child's.
 * "the options a child's thread takes" in test/child-process.test.mjs and "an
 * emulated child" in native/root/test/conformance.mjs start a child with each.
 */
export const WORKER_FLAGS = new Set([
  '--experimental-vm-modules', '--experimental-wasm-modules', '--experimental-import-meta-resolve',
  '--experimental-transform-types', '--no-experimental-strip-types',
  '--no-experimental-require-module', '--no-experimental-detect-module',
  '--experimental-eventsource', '--no-experimental-websocket', '--no-experimental-global-navigator',
  '--enable-source-maps', '--preserve-symlinks',
  '--no-warnings', '--no-deprecation', '--throw-deprecation', '--trace-warnings', '--trace-deprecation', '--pending-deprecation',
  '--no-network-family-autoselection',
  '--tls-min-v1.0', '--tls-min-v1.1', '--tls-min-v1.2', '--tls-min-v1.3', '--tls-max-v1.2', '--tls-max-v1.3',
]);
/** The same, for the options that come with a value: `--conditions=x` or `--conditions x`. */
export const WORKER_VALUES = new Set([
  '--conditions', '-C', '--disable-warning', '--unhandled-rejections',
  '--dns-result-order', '--max-http-header-size', '--network-family-autoselection-attempt-timeout',
]);
/** What worker-main.mjs runs before the program, by the option that names it. */
const PRELOADS = { '-r': 'requires', '--require': 'requires', '--import': 'imports', '--loader': 'loaders', '--experimental-loader': 'loaders' };
const ENV_FILES = new Set(['--env-file', '--env-file-if-exists']);

/**
 * What `node --check` adds to them. Only vm.SourceTextModule parses an ES module
 * without running it: it exists under the first of these, and says that it is
 * experimental without the second. Nothing of the checked file runs to miss
 * another warning.
 */
const CHECK_FLAGS = ['--experimental-vm-modules', '--disable-warning=ExperimentalWarning'];

// Node options that take a value; everything else starting with '-' is a flag.
const VALUED = new Set([...Object.keys(PRELOADS), ...ENV_FILES, ...WORKER_VALUES, '--input-type', '--title', '--max-old-space-size']);

/**
 * Parse `node [options] [script | -e code | -p code | --check script] [args...]`
 * as Node does: its options go on until the first argument that is not one, or
 * `--`, so they may follow the code of `-e`, and the last `-e` is the one that
 * runs. `-p code` and `-pe code` are `--print --eval code`.
 * `flags` keeps the other options, for startNodeWorker to act on: PTC's
 * bootstrap passes `--experimental-vm-modules` there, and its heap cap arrives
 * the same way. `refused` is Node's own usage error for what it will not start.
 * @returns {{ script?: string, code?: string, print?: boolean, check?: boolean, args: string[], flags: string[], version?: boolean, refused?: string }}
 */
export function parseNodeArgv(args, cwd) {
  const flags = [];
  let code;
  let print = false;
  let check = false;
  let rest = [];
  for (let i = 0; i < args.length; i++) {
    const arg = args[i];
    if (arg === '-v' || arg === '--version') return { version: true, args: [], flags };
    if (arg === '--') { rest = args.slice(i + 1); break; }
    if (!arg.startsWith('-')) { rest = args.slice(i); break; }
    if (arg === '-e' || arg === '--eval' || arg === '-pe') {
      const value = args[++i];
      // Node takes the next argument for the code, unless that is another option.
      if (value === undefined || value.startsWith('-')) return { refused: `${arg === '-pe' ? '--eval' : arg} requires an argument`, args: [], flags };
      code = value;
      if (arg === '-pe') print = true;
    } else if (arg.startsWith('--eval=')) {
      code = arg.slice('--eval='.length);
    } else if (arg === '-p' || arg === '--print') {
      print = true;
      // Alone, it prints the value of the program on stdin.
      if (args[i + 1] !== undefined && !args[i + 1].startsWith('-')) code = args[++i];
    } else if (arg === '-c' || arg === '--check') {
      check = true;
    } else {
      flags.push(arg);
      if (VALUED.has(arg)) {
        const value = args[i + 1];
        if (value !== undefined) flags.push(value);
        i++;
      }
    }
  }
  if (check && code !== undefined) return { refused: 'either --check or --eval can be used, not both', args: [], flags };
  // Only the first file is checked; with none, the program on stdin is.
  if (check) return { check, ...(rest.length > 0 ? { script: path.resolve(cwd, rest[0]) } : {}), args: [], flags };
  if (code !== undefined || print) return { code, print, args: rest, flags };
  if (rest.length > 0) return { script: path.resolve(cwd, rest[0]), args: rest.slice(1), flags };
  return { args: [], flags };
}

/**
 * What the options before the program (parseNodeArgv's `flags`) ask of the child:
 * the preloads worker-main.mjs runs, the files its environment comes from, the
 * options its Worker takes, and what `--input-type` says the code of `-e` is.
 * Any other option is left out, as before.
 * `refused` is Node's own usage error for an option that lacks its value.
 */
function readOptions(flags) {
  const options = { preload: { requires: [], imports: [], loaders: [] }, envFiles: [], execArgv: [] };
  for (let i = 0; i < flags.length; i++) {
    const given = flags[i];
    const equals = given.startsWith('--') ? given.indexOf('=') : -1;
    const name = equals < 0 ? given : given.slice(0, equals);
    if (WORKER_FLAGS.has(given)) options.execArgv.push(given);
    if (!VALUED.has(name)) continue;
    const value = equals < 0 ? flags[++i] : given.slice(equals + 1);
    if (name === '--input-type') options.inputType = value;
    if (!(name in PRELOADS) && !ENV_FILES.has(name) && !WORKER_VALUES.has(name)) continue;
    // Node takes the next argument for the value, unless that is another option.
    if (!value || (equals < 0 && value.startsWith('-'))) return { ...options, refused: `${given} requires an argument` };
    if (name in PRELOADS) options.preload[PRELOADS[name]].push(value);
    else if (ENV_FILES.has(name)) options.envFiles.push({ file: value, optional: name === '--env-file-if-exists' });
    else options.execArgv.push(...(equals < 0 ? [name, value] : [given]));
  }
  return options;
}

/**
 * The variables of the child's `--env-file`s. Node reads them before it starts
 * anything, so they are read here and the child starts with them: a later file
 * wins over an earlier one. `refused` and `notes` are what Node says of a file
 * it cannot use: one it cannot open is "not found", which
 * `--env-file-if-exists` lets pass, and one it cannot read, a directory, is
 * "invalid format".
 */
function readEnvFiles(files, cwd) {
  const variables = {};
  const notes = [];
  for (const { file, optional } of files) {
    let text;
    try {
      text = fs.readFileSync(path.resolve(cwd, file), 'utf8');
    } catch (error) {
      if (error.syscall === 'read') return { notes, refused: `${file}: invalid format` };
      if (!optional) return { notes, refused: `${file}: not found` };
      notes.push(`${file} not found. Continuing without it.`);
      continue;
    }
    Object.assign(variables, parseEnv(text));
  }
  return { variables, notes };
}

/**
 * The worker's own heap cap (`resourceLimits`), from the child's `--max-old-space-size`.
 * Only a cap below this isolate's limit applies: a worker's default is already
 * about that, and a larger one would let a runaway child grow until iOS kills
 * the whole app, where the default makes only the child fail.
 */
function workerLimits(flags) {
  let mb;
  for (let i = 0; i < flags.length && mb === undefined; i++) {
    const inline = /^--max-old-space-size=(\d+)$/.exec(flags[i]);
    if (inline) mb = Number(inline[1]);
    else if (flags[i] === '--max-old-space-size' && /^\d+$/.test(flags[i + 1] ?? '')) mb = Number(flags[i + 1]);
  }
  if (!(mb > 0)) return undefined;
  const ceiling = v8.getHeapStatistics().heap_size_limit / 2 ** 20;
  return mb < ceiling ? { maxOldGenerationSizeMb: mb } : undefined;
}

/**
 * The parent end of a `stdio.control` pipe. Bytes written here reach the
 * worker's `net.Socket({ fd: 7 })` stand-in over its message port, and bytes
 * written there arrive here. No inherited descriptor is involved (a worker has
 * none); PTC speaks one JSON message per line in both directions.
 */
function controlPipe(worker) {
  const stream = new Duplex({
    read() {},
    write(chunk, _encoding, callback) {
      try { worker.postMessage({ control: Buffer.from(chunk) }); callback(); }
      catch (error) { callback(error); }
    },
    final(callback) { try { worker.postMessage({ controlEnd: true }); } catch {} callback(); },
    destroy(error, callback) { try { worker.postMessage({ controlEnd: true }); } catch {} callback(error); },
  });
  worker.on('message', (message) => {
    if (message?.control !== undefined) stream.push(Buffer.from(message.control));
    else if (message?.controlEnd) stream.push(null);
  });
  worker.on('exit', () => {
    if (stream.destroyed) return;
    stream.push(null);
    stream.destroy();
  });
  return stream;
}

/** When all that `stream` holds has been read: its 'end', or its 'close' if it was destroyed before that. */
export function readToEnd(stream) {
  return new Promise((resolve) => {
    if (stream.readableEnded || stream.destroyed) return resolve();
    stream.once('end', resolve);
    stream.once('close', resolve);
  });
}

/**
 * Run one emulated Node child. A child that signals itself (self-signal.cjs) ends
 * with that signal: `signal` names it, and `exited` gives 128 plus its number, as a
 * shell reports it. `exited` settles when the child's thread is gone, which says
 * nothing of its output: `stdout` and `stderr` are to be read to their end.
 * @param {object} spec - what parseNodeArgv returns, and { cwd, env, stdin: boolean, ipc: boolean, control: boolean }
 * @returns {{ worker: Worker, stdin?: import('node:stream').Writable, stdout, stderr, control?: import('node:stream').Duplex, exited: Promise<number>, signal: string | null }}
 */
export function startNodeWorker({ script, code, print, check, refused: usage, args = [], flags = [], cwd, env, stdin = false, ipc = false, control = false }) {
  const options = readOptions(flags);
  const files = usage ?? options.refused ? { notes: [] } : readEnvFiles(options.envFiles, cwd);
  let refused = usage ?? options.refused ?? files.refused;
  // As in Node, a variable the child was given wins over a file's.
  const workerEnv = { ...files.variables, ...(env ?? process.env) };
  // The child entry reads this and opens fd 7; it is consumed, not inherited.
  if (control) workerEnv.DSH_SUBPROCESS_CONTROL = 'pipe';
  // Marks every thread of this child, the workers it starts included.
  const token = randomUUID();
  workerEnv.DSH_IOS_PROCESS = token;
  let signal = null;
  const limits = workerLimits(flags);
  const start = (execArgv) => new Worker(MAIN, {
    workerData: { script, code, print, check, inputType: options.inputType, cwd, ipc, stdin, control, preload: options.preload, refused: refused !== undefined },
    // process.argv is [execPath, <worker entry>, ...argv]; worker-main puts the script at [1], or nothing for `-e`.
    argv: args,
    env: workerEnv,
    stdout: true,
    stderr: true,
    execArgv: [...PRELOAD, ...execArgv],
    ...(limits ? { resourceLimits: limits } : {}),
    // Node's per-worker fd bookkeeping misreads module-loader fds on iOS and
    // floods stderr with "unmanaged mode" warnings; the worker owns no fds we close.
    trackUnmanagedFds: false,
  });
  let worker;
  try {
    worker = start(refused === undefined ? [...options.execArgv, ...(check ? CHECK_FLAGS : [])] : []);
  } catch (error) {
    // Node checks its options together before it starts anything:
    // `--unhandled-rejections=sometimes`, `--tls-min-v1.3 --tls-max-v1.2`. A Worker
    // makes that check of its execArgv and throws what Node would print, so the
    // child starts without the options, only to end as Node does.
    if (error.code !== 'ERR_WORKER_INVALID_EXEC_ARGV') throw error;
    refused = error.message.replace(/^Initiated Worker with invalid execArgv flags: /, '');
    worker = start([]);
  }
  // Our own stderr, so a failure to start (e.g. a missing script) is reported
  // the way a real child would print it.
  const stderr = new PassThrough();
  // What Node says of its options before it starts, or instead of starting: worker-main.mjs then exits 9.
  for (const note of files.notes) stderr.write(`${note}\n`);
  if (refused !== undefined) stderr.write(`node: ${refused}\n`);
  worker.stderr.pipe(stderr, { end: false });
  onSignalFromItself(token, (name) => {
    if (signal) return;
    signal = name;
    worker.terminate();
  });
  const exited = new Promise((resolve) => {
    // What ended the thread, as a process prints the error it dies of: after all it wrote itself.
    let failure;
    worker.on('error', (error) => { failure = `${failure ?? ''}${error?.stack ?? error}\n`; });
    worker.on('exit', (exitCode) => {
      children.delete(token);
      // The thread is gone, and a reader slower than it has not read all it wrote:
      // this thread took the output over, megabytes of it at once. So stderr ends
      // when that has gone through it, which for a reader that kept up is now.
      if (worker.stderr.readableLength === 0) stderr.end(failure);
      else readToEnd(worker.stderr).then(() => stderr.end(failure));
      if (signal) resolve(128 + os.constants.signals[signal]);
      else resolve(failure !== undefined && exitCode === 0 ? 1 : exitCode ?? 1);
    });
  });
  // stdin travels over the worker port (see worker-main.mjs): Node's own
  // worker stdin keeps the thread alive even when the script never reads it.
  const input = stdin ? new Writable({
    write(chunk, _encoding, callback) { try { worker.postMessage({ stdin: Buffer.from(chunk) }); } catch {} callback(); },
    final(callback) { try { worker.postMessage({ stdinEnd: true }); } catch {} callback(); },
  }) : undefined;
  const pipe = control ? controlPipe(worker) : undefined;
  return { worker, stdin: input, stdout: worker.stdout, stderr, control: pipe, exited, get signal() { return signal; } };
}
