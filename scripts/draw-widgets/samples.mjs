// What main.swift draws: every widget of the apps in a folder, with its files put together as the app
// does, and what `fishpocket` offers there. node samples.mjs <apps folder> <samples.json> <boot.json>
import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';
import { bundle } from '../../engine/skills/mini-apps/scripts/check-widgets.mjs';

const [apps, samples, boot] = process.argv.slice(2);
const root = path.join(import.meta.dirname, '../..');
// The app's own compiler.
const { sucrase } = (() => {
  const context = vm.createContext({});
  vm.runInContext(fs.readFileSync(path.join(root, 'app/DshIOS/MiniApps/Runtime/miniapp-sucrase.js'), 'utf8'), context);
  return context;
})();
const sdk = JSON.parse(fs.readFileSync(path.join(root, 'engine/skills/mini-apps/sdk.json'), 'utf8'));
fs.writeFileSync(boot, JSON.stringify({ version: sdk.version, methods: Object.fromEntries(Object.entries(sdk.methods).map(([name, method]) => [name, { available: method.inWidget === true }])) }));
fs.writeFileSync(samples, JSON.stringify(fs.readdirSync(apps).filter((app) => fs.existsSync(path.join(apps, app, 'app.json'))).flatMap((app) => {
  const folder = path.resolve(apps, app);
  const json = JSON.parse(fs.readFileSync(path.join(folder, 'app.json'), 'utf8'));
  const kept = path.join(folder, 'data.json');
  const data = fs.existsSync(kept) ? JSON.parse(fs.readFileSync(kept, 'utf8')) : {};
  return Object.entries(json.widgets ?? {}).map(([key, widget]) => ({
    app, key, name: key, sdk: json.sdk, sizes: widget.sizes, folder, code: bundle(folder, widget.file, sucrase).code,
    data: Object.fromEntries(Object.entries(data).map(([name, value]) => [name, JSON.stringify(value)])),
  }));
})));
