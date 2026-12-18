# Node and packages

For running `node` on more than a short script, starting a server, or adding packages with `pnpm`.

## Node

Node 24 runs in jitless mode: pure JavaScript is several times slower than on a desktop, and most work is unaffected.

- `child_process` works, but it reaches this same emulated shell. Only the commands on this page can be spawned.
- `process.execPath` is the app, not a binary named `node`. Spawning it, `node` or `/usr/bin/node` starts a Node child, which runs as a worker thread in the same process (its `process.pid` is the app's). A child that signals that pid (`process.kill(process.pid, …)`) signals only itself, as on Unix: a signal it listens for reaches its listener, any other ends the child, not the app.
- `node` options that work as in Node: the preloads `-r` / `--require` and `--import` (a path, or a package found from the working directory), `--loader`, `--env-file` and `--env-file-if-exists`, `--conditions` / `-C`, `--input-type`, `--check` / `-c` (a syntax check: nothing of the file runs), `--enable-source-maps`, `--experimental-vm-modules` and the warning switches (`--no-warnings`, `--no-deprecation`, `--trace-warnings`, `--disable-warning`, `--unhandled-rejections`). `--max-old-space-size` below the default is a cap the app holds the child to from outside: a child whose heap is found over it is ended, with `ERR_WORKER_OUT_OF_MEMORY` on stderr and exit code 1 (a value above the default is ignored, it never raises the limit). Garbage not yet collected counts, as V8 itself is not given the cap: a heap runs up to about twice its live data here, so a child can be ended while its live data is still under the cap. Leave it room. Module hooks (`--loader`, `module.register()`) run on a thread of their own, without your working directory: use absolute paths in them.
- Other `node` options are accepted without an error, and nearly all of them do nothing. So `node --test` finds no test files, runs nothing and exits 0: run each test file by name, `node file.test.js`. `--watch` runs once and `--inspect` opens no debugger.
- `node -e` and `node -p` run their code as Node does: `import`, `export` or a top-level `await` make it an ES module (which `-p` cannot print), anything else is a script with `require` and Node's own modules as globals (`node -p "os.platform()"`). TypeScript there is not stripped: put it in a `.ts` file.
- Give `node` its options on the command line, or to `fork()` as its `execArgv`. A forked child given no `execArgv` gets none of its parent's options, and a preload named in `NODE_OPTIONS` is looked up from the app's directory, not yours, and fails.
- `ctx.subprocess.spawn` with `stdio.control: 'pipe'` gets a duplex control stream, carried over the worker's message port rather than an inherited descriptor. PTC's `run_code` uses it, including its `net.Socket({ fd: 7 })`; the fd number is a stand-in, so do not use other descriptor numbers for this. The child is still a worker thread, not a process: a native crash takes the app down with it.
- `http.createServer` works, and dev servers listen on `127.0.0.1`.
- WebAssembly works but runs interpreted, so wasm tools are slow.
- A plain `node` script can use the filesystem, network, `node:sqlite` and worker threads, and `node file.ts` runs TypeScript.

## Packages

- `pnpm add`, `pnpm install`, `pnpm run` and `pnpx` work, and pure JavaScript packages are fine. `pnpm add` creates `package.json` if there is none.
- **Do not run `pnpm init`, and remove a `packageManager` field.** With that field in `package.json` every pnpm command fails with "ships no native binary for ios-arm64". `pnpm init` writes it, and many projects already have it. Delete the field (tell the user you did), and pnpm works again.
- **Packages with native binaries do not work.** Anything shipping a `.node` addon or a platform executable (`esbuild`, `sharp`, `better-sqlite3`, `swc`, Turbopack, TypeScript 7) installs but fails when used, typically with "Unsupported platform: ios arm64". Say so instead of retrying. Next.js needs `next dev --webpack`; `esbuild-wasm` does not work either, because it needs a child process.
- **A DSH plugin's Host code gets a partial `sharp`.** Inside the engine `sharp` is a stand-in over iOS's ImageIO: `metadata()`, `rotate()` with no arguments, `resize({ width, height, fit: 'inside', withoutEnlargement })`, `toColourspace('srgb')`, `jpeg({ quality })`, `raw()`, `clone()` and `toBuffer()`, on Buffer input. Anything else, including WebP and PNG output, throws `sharp: … is not supported on iOS`. It reports `hasAlpha: false` for every image and flattens transparency onto white. A plain `node` script does not get it.
- Install scripts do not run. `pnpm` may print `ERR_PNPM_IGNORED_BUILDS` afterwards: the package is still installed.
