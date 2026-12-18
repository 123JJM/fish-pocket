# What the app set aside

For bringing back a setting or a session the app moved out of the way so that the engine could start.

## Settings

`~/.ios/recovery/<time>-<step>/` holds the settings files (`~/.dsh/.credentials.yaml`, `~/.dsh/profiles/web/*`) that the app's launch-screen repair replaced when the engine would not start, at their paths relative to `~/.dsh`. When the user asks to get a key or setting back from there, copy what they want into the current file rather than the whole file back: the old one is what kept the engine down.

## Sessions

Do not copy, rename or move folders under `~/.dsh/sessions` by hand. A session's folder name must match the `id` and `cwd` in its log's first line; one that does not keeps every session and Bot from opening. The app then asks the user, and only if they agree moves it whole into `~/.ios/quarantined-sessions/<time>/<project>/<session>/`. To bring one back, put it at `~/.dsh/sessions/<project>/<id>`: `<id>` is the `id` in its log's first line (a `.zstd` log is Zstandard-compressed; read it with `node:zlib`), `<project>` the folder holding the other sessions of the same `cwd`. It shows up once the app is reopened.
