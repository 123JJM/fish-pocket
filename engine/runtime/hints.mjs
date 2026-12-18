// One line of advice after the failures an agent meets most in this app, where what a desktop tool
// prints sends it looking for something that is not here. The ios-environment skill has the whole
// picture, but a command that fails is mostly retried without reading it (git already answers a
// missing subcommand this way: runtime/git/index.mjs). So the line that says what works goes next
// to the error. One line each, and only beside the error it answers: output stays in the conversation.
import { PassThrough } from 'node:stream';

const line = (text) => `hint: ${text}\n`;

/** Package managers that are not in the shell: pnpm does their work (the skill's "Missing" table). */
const PACKAGE_MANAGERS = ['npm', 'npx', 'yarn', 'corepack'];
const NOT_FOUND = new RegExp(`(?:^|[\\s:])(${PACKAGE_MANAGERS.join('|')}): command not found`, 'm');

/** For what a shell line printed: a hint when it failed for want of npm or one of its kin. */
export function missingCommandHint(stderr) {
  const name = NOT_FOUND.exec(String(stderr ?? ''))?.[1];
  if (!name) return '';
  return line(`${name} is not in this app's shell. Use pnpm: pnpm add <package>, pnpm install, pnpm run <script>, pnpx <tool>. Do not run pnpm init: pnpm add creates package.json.`);
}

/**
 * A shell result with that hint added to what it wrote on stderr. Whatever the line's exit code: a
 * script that looks for npm and goes on (`npm -v; ls`) ends well, and its reader still needs to know.
 */
export function withMissingCommandHint(result) {
  const hint = missingCommandHint(result?.stderr);
  if (!hint) return result;
  const stderr = String(result.stderr ?? '');
  return { ...result, stderr: `${stderr}${stderr.endsWith('\n') ? '' : '\n'}${hint}` };
}

const HARDWARE = '-c:v h264_videotoolbox -b:v 4M (or hevc_videotoolbox)';
/** Encoders people name that this FFmpeg does not have (native/ffmpeg), and what it has for the job. */
const ENCODERS = [
  [/^(libmp3lame|libshine|mp3)$/, 'this FFmpeg has no MP3 encoder and none can be added: only a pure-JavaScript or pure-Python encoder could make an MP3 in this app. It writes AAC: -c:a aac out.m4a'],
  [/^(libx264|libx264rgb|libopenh264|libx265)$/, `this FFmpeg has no libx264 or libx265 and none can be added. H.264 and HEVC come from the phone's encoder: ${HARDWARE}; -crf and -preset do not apply`],
  [/^(libvpx|libvpx-vp9|vp8|vp9|libaom-av1|libsvtav1|librav1e|av1)$/, `VP8, VP9 and AV1 cannot be written here, so no .webm: write H.264 MP4 instead: ${HARDWARE}`],
];

/** For what ffmpeg printed: a hint when it failed for want of an encoder. */
export function ffmpegHint(stderr) {
  const text = String(stderr ?? '');
  const name = /Unknown encoder '([^']+)'/.exec(text)?.[1]
    ?? /Default encoder for format \S+ \(codec ([^)]+)\) is probably disabled/.exec(text)?.[1];
  if (!name) return '';
  const known = ENCODERS.find(([names]) => names.test(name));
  return line(known ? known[1] : `this FFmpeg has no '${name}' encoder. It writes video with h264_videotoolbox or hevc_videotoolbox (give -b:v) and audio with aac, flac, alac or pcm_s16le`);
}

/** For what pip printed: a hint when it failed because the package needs compiled code. */
export function pipHint(output) {
  const text = String(output ?? '');
  if (/Failed building wheel for |Failed to build |failed-wheel-build-for-install|metadata-generation-failed/.test(text)) {
    return line('this package needs compiled code, and nothing compiles in this app, so it cannot be installed here. numpy, pandas, lxml and Pillow are built in; for anything else, look for a pure-Python package.');
  }
  if (/\(from versions: none\)/.test(text)) {
    return line('if the name is right, this package ships only compiled builds for other platforms and cannot be installed in this app. Look for a pure-Python package.');
  }
  return '';
}

/** Whether a Python process's argv is pip: `pip …`, a venv's `bin/pip …`, or `python -m pip …`. */
export function runsPip(argv) {
  const words = argv.map(String);
  return /(^|\/)pip[\d.]*$/.test(words[0] ?? '') || words.some((word, index) => word === 'pip' && words[index - 1] === '-m');
}

const TAIL = 16 * 1024;

/**
 * A process of a linked program (native-process.mjs) that says one more line on its stderr when it
 * fails and `hint` has one for what it printed: the end of its stderr, and of its stdout with `both`
 * (pip reports a failed build on either). Its streams and exit are otherwise as they were.
 */
export function withHint(child, hint, { both = false } = {}) {
  let tail = '';
  const through = (source) => {
    const copy = new PassThrough();
    source.on('data', (chunk) => {
      tail = (tail + chunk.toString('latin1')).slice(-TAIL);
      copy.write(chunk);
    });
    return copy;
  };
  const ended = (source) => new Promise((resolve) => {
    if (source.readableEnded || source.destroyed) return resolve();
    source.once('end', resolve);
    source.once('close', resolve);
  });
  const sources = both ? [child.stderr, child.stdout] : [child.stderr];
  const finished = Promise.all(sources.map(ended));
  const stderr = through(child.stderr);
  const stdout = both ? through(child.stdout) : child.stdout;
  const exited = child.exited.then(async (result) => {
    // What it wrote last may still be on its way when it has exited.
    await Promise.race([finished, new Promise((resolve) => setTimeout(resolve, 100))]);
    let said = '';
    if (result.code) {
      try { said = hint(tail) ?? ''; } catch { /* a hint is never worth failing the command for */ }
    }
    if (said) stderr.write(said);
    stderr.end();
    if (both) stdout.end();
    return result;
  });
  return { ...child, stdout, stderr, exited };
}
