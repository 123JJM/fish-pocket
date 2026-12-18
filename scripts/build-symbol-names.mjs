#!/usr/bin/env node
// The names of the SF Symbols iOS 17.0 has, for the widget checker (a Mini App's widget may use
// those: docs/mini-app-widgets.md, 图标). Read from an installed iOS 17.0 simulator runtime. The
// list is fixed with `"api": 1`: run again only to mend it.
import { execFileSync } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const root = path.join(path.dirname(fileURLToPath(import.meta.url)), '..');
const { runtimes } = JSON.parse(execFileSync('xcrun', ['simctl', 'list', 'runtimes', '-j'], { encoding: 'utf8' }));
const runtime = runtimes.find((one) => one.platform === 'iOS' && one.version.startsWith('17.0'));
if (!runtime) throw new Error('needs the iOS 17.0 simulator runtime (Xcode → Settings → Components)');
const plist = path.join(runtime.runtimeRoot, 'System/Library/PrivateFrameworks/SFSymbols.framework/CoreGlyphs.bundle/name_availability.plist');
const { symbols } = JSON.parse(execFileSync('plutil', ['-convert', 'json', '-o', '-', plist], { encoding: 'utf8', maxBuffer: 1 << 26 }));
const names = Object.keys(symbols).sort();
fs.writeFileSync(path.join(root, 'engine/skills/mini-apps/scripts/sf-symbols-17.txt'), names.join('\n') + '\n');
console.log(`${names.length} names`);
