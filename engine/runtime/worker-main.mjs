// Entry of every emulated Node child: a worker thread standing in for a
// process (iOS cannot spawn one). Workers cannot chdir, so the working
// directory is emulated per worker (worker-cwd.mjs).
import { parentPort, workerData } from 'node:worker_threads';
import Module, { createRequire, syncBuiltinESMExports } from 'node:module';
import net from 'node:net';
import path from 'node:path';
import { Duplex, Readable } from 'node:stream';
import { pathToFileURL } from 'node:url';
import { installChildProcess } from './child-process.mjs';
import { emulateCwd } from './worker-cwd.mjs';
import { installWorkerDefaults } from './worker-defaults.mjs';
import { installSegmenter } from './intl-segmenter.mjs';
import { installTextDecoder } from './text-decoder.mjs';

/**
 * The file `node <script>` runs: the CLI finds it as require() does, so
 * `node scripts/postinstall` reaches postinstall.js, while import() takes a path
 * literally. Undefined for a script that cannot be found.
 */
function entryOf(script) {
  try { return createRequire(script).resolve(script); } catch { return undefined; }
}

/**
 * Run `file` as the program of this child. Loaded with import(), it would be a
 * module that another one asked for, and scripts tell the two apart: one that
 * does its work under `if (require.main === module)` or `if (import.meta.main)`
 * then does nothing, prints nothing and exits 0.
 *
 * Module.runMain is what Node itself calls on the file of `node <file>` and on
 * the file of a worker (lib/internal/main/run_main_module.js, worker_thread.js),
 * this one included; called again here, it makes `file` the entry point the
 * same way. It is not a documented API: Node keeps it on node:module for
 * preloads that replace it. "the script node is given is the main module" in
 * test/child-process.test.mjs and "an emulated child" in
 * native/root/test/conformance.mjs fail when a Node upgrade changes it.
 *
 * It returns before the program has run, and a program that fails to load or
 * throws ends the child with an uncaught exception, as it did under import().
 */
function runAsMain(file) {
  Module.runMain(file);
}

/**
 * PTC's bootstrap opens its control channel as `new net.Socket({ fd: 7 })`.
 * A worker has no inherited descriptor, so fd 7 stands for this duplex over
 * the parent port: bytes written to it go to the provider's control stream and
 * back, one JSON message a line. Installed before the child program loads, so
 * its `import { Socket } from 'node:net'` sees the replacement.
 */
function installControlChannel() {
  const control = new Duplex({
    read() {},
    write(chunk, _encoding, callback) {
      try { parentPort.postMessage({ control: Buffer.from(chunk) }); callback(); }
      catch (error) { callback(error); }
    },
    final(callback) { try { parentPort.postMessage({ controlEnd: true }); } catch {} callback(); },
    destroy(error, callback) { try { parentPort.postMessage({ controlEnd: true }); } catch {} callback(error); },
  });
  parentPort.on('message', (data) => {
    if (data?.control !== undefined) control.push(Buffer.from(data.control));
    else if (data?.controlEnd) {
      control.push(null);
      // Nothing else will arrive on it; the channel no longer holds the thread.
      parentPort.unref();
    }
  });
  const Base = net.Socket;
  class ControlSocket extends Base {
    constructor(...args) {
      const options = args[0];
      if (options && typeof options === 'object' && options.fd === 7) return control;
      super(...args);
    }
  }
  net.Socket = ControlSocket;
  syncBuiltinESMExports();
  // Like a process's pipe, the channel is the child's reason to stay alive.
  parentPort.ref();
  return control;
}

emulateCwd(workerData.cwd);
process.argv[1] = workerData.script ?? '[eval]';

// The parent's messages: stdin chunks and fork() IPC. The port only keeps
// this thread alive while there is a reason to wait on it — IPC is
// connected, or the script is actually reading stdin — so a script that
// never touches stdin exits when its own work is done, like a process.
let stdin;
if (workerData.stdin) {
  stdin = new Readable({ read() { parentPort.ref(); } });
  Object.defineProperty(process, 'stdin', { value: stdin, configurable: true });
}
parentPort.on('message', (data) => {
  if (data?.stdin !== undefined) stdin?.push(Buffer.from(data.stdin));
  else if (data?.stdinEnd) { stdin?.push(null); if (!workerData.ipc && !workerData.control) parentPort.unref(); }
  else if (data && 'ipc' in data) process.emit('message', data.ipc);
});
if (workerData.ipc) {
  process.send = (message, ...rest) => { parentPort.postMessage({ ipc: message }); rest.find((a) => typeof a === 'function')?.(null); return true; };
  process.connected = true;
} else if (!workerData.control) {
  parentPort.unref();
}
if (workerData.control) installControlChannel();
installSegmenter();
installTextDecoder();
// Children of this child go through the same emulation.
installWorkerDefaults();
installChildProcess();

if (workerData.script !== undefined) {
  const entry = entryOf(workerData.script);
  // A script that cannot be found is left to import() to report.
  if (entry === undefined) await import(pathToFileURL(workerData.script).href);
  else runAsMain(entry);
} else {
  const filename = path.join(process.cwd(), '[eval]');
  const require = createRequire(filename);
  const module = { exports: {}, require, filename, id: '[eval]' };
  // eslint-disable-next-line no-new-func
  const run = new Function('require', 'module', 'exports', '__filename', '__dirname', workerData.print ? `return (${workerData.code}\n)` : workerData.code);
  const value = await run(require, module, module.exports, filename, process.cwd());
  if (workerData.print) console.log(value);
}
