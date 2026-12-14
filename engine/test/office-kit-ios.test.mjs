// office_render on iOS: the presets' tool-office runs against office-kit-ios,
// which draws PDF pages with CoreGraphics (native/image/pdf.c) in place of the
// LibreOffice service iOS cannot run. DS Bot's `office` skill turns the tool on
// and tells the model to read a PDF the user sent with it; before the stand-in
// every call failed with "The document converter is unavailable."
// Needs a host build of the image addon (scripts/build-image-addon.sh).
import test from 'node:test';
import assert from 'node:assert/strict';
import { createRequire } from 'node:module';
import { Context } from '@deepseek-ai/cordis';
import * as toolOffice from '@deepseek-ai/dsh-tool-office';
import OfficeKitIos, { renderPdf } from '../plugins/office-kit-ios/index.mjs';
import { imageBinding } from '../shims/dsh-image.mjs';

const require = createRequire(import.meta.url);
const sharp = require(new URL('../node_modules/sharp/./dist/index.cjs', import.meta.url).pathname);
const addon = imageBinding();
const skip = addon === null ? 'image addon not built (scripts/build-image-addon.sh)' : false;

/**
 * A PDF with one page per spec, each a 200 x 100 pt media box: red left half, blue right half, and a green square
 * in the top-left corner, so a wrong rotation or crop shows in the corners.
 */
function pdf(pages) {
  const objects = [];
  const add = (body) => objects.push(body);
  const catalog = add(null);
  const tree = add(null);
  const kids = pages.map(({ rotate = 0, crop, media = [0, 0, 200, 100] }) => {
    const content = '1 0 0 rg 0 0 100 100 re f 0 0 1 rg 100 0 100 100 re f 0 1 0 rg 0 80 20 20 re f';
    const stream = add(`<< /Length ${content.length} >>\nstream\n${content}\nendstream`);
    return add(`<< /Type /Page /Parent ${tree} 0 R /MediaBox [${media.join(' ')}]${crop ? ` /CropBox [${crop.join(' ')}]` : ''} /Rotate ${rotate} /Contents ${stream} 0 R >>`);
  });
  objects[catalog - 1] = `<< /Type /Catalog /Pages ${tree} 0 R >>`;
  objects[tree - 1] = `<< /Type /Pages /Kids [${kids.map((kid) => `${kid} 0 R`).join(' ')}] /Count ${kids.length} >>`;
  let out = '%PDF-1.4\n';
  const offsets = objects.map((body, i) => {
    const at = out.length;
    out += `${i + 1} 0 obj\n${body}\nendobj\n`;
    return at;
  });
  const xref = out.length;
  out += `xref\n0 ${objects.length + 1}\n0000000000 65535 f \n${offsets.map((at) => `${String(at).padStart(10, '0')} 00000 n \n`).join('')}`;
  out += `trailer\n<< /Size ${objects.length + 1} /Root ${catalog} 0 R >>\nstartxref\n${xref}\n%%EOF\n`;
  return Buffer.from(out, 'latin1');
}

const doc = pdf([{}, { rotate: 90 }, { rotate: 270 }, { crop: [100, 0, 200, 100] }, { rotate: 180 }]);

async function corners(png) {
  const { data, info } = await sharp(png).raw().toBuffer({ resolveWithObject: true });
  const name = { '255,0,0': 'red', '0,0,255': 'blue', '0,255,0': 'green' };
  const at = (x, y) => {
    const i = (y * info.width + x) * info.channels;
    return name[[data[i], data[i + 1], data[i + 2]].join(',')] ?? [data[i], data[i + 1], data[i + 2]].join(',');
  };
  const [r, b] = [info.width - 4, info.height - 4];
  return { size: `${info.width}x${info.height}`, tl: at(3, 3), tr: at(r, 3), bl: at(3, b), br: at(r, b) };
}

const limits = { maxImages: 20, maxPixels: 8_388_608, maxDimension: 8192, maxBytes: 32 * 1024 * 1024 };
const source = (bytes) => ({ key: 'k', version: '1', bytes: bytes.byteLength, read: async () => ({ bytes, version: '1' }) });

test('pages come out the way a viewer shows them: rotation and crop box applied', { skip }, async () => {
  const result = await renderPdf(addon, { extension: 'pdf', source: source(doc), ...limits, dpi: 72 });
  assert.equal(result.pageCount, 5);
  assert.equal(result.dpi, 72);
  assert.deepEqual(result.missingFonts, []);
  assert.deepEqual(await Promise.all(result.images.map(({ png }) => corners(png))), [
    { size: '200x100', tl: 'green', tr: 'blue', bl: 'red', br: 'blue' },
    { size: '100x200', tl: 'red', tr: 'green', bl: 'blue', br: 'blue' },
    { size: '100x200', tl: 'blue', tr: 'blue', bl: 'green', br: 'red' },
    { size: '100x100', tl: 'blue', tr: 'blue', bl: 'blue', br: 'blue' },
    { size: '200x100', tl: 'blue', tr: 'red', bl: 'blue', br: 'green' },
  ]);
  assert.deepEqual(result.images.map(({ page, width, height }) => [page, width, height]),
    [[1, 200, 100], [2, 100, 200], [3, 100, 200], [4, 100, 100], [5, 200, 100]]);
});

test('the stock selection rules: pages outside the document, too many, too large; default 144 DPI', { skip }, async () => {
  const one = await renderPdf(addon, { extension: 'pdf', source: source(doc), ...limits, pages: [2] });
  assert.deepEqual(one.images.map(({ page, width, height }) => [page, width, height]), [[2, 200, 400]]);
  assert.equal(one.dpi, 144);
  await assert.rejects(renderPdf(addon, { extension: 'pdf', source: source(doc), ...limits, pages: [6] }),
    { code: 'invalid-request', message: 'Selected page lies outside the 5-page document.' });
  await assert.rejects(renderPdf(addon, { extension: 'pdf', source: source(doc), ...limits, maxImages: 4 }),
    { code: 'output-too-large' });
  await assert.rejects(renderPdf(addon, { extension: 'pdf', source: source(doc), ...limits, pages: [1], dpi: 600, maxDimension: 1000 }),
    { code: 'output-too-large', message: /Page 1 at 600 DPI is 1667x834 pixels/ });
  await assert.rejects(renderPdf(addon, { extension: 'pdf', source: source(doc), ...limits, maxBytes: 100 }),
    { code: 'output-too-large' });
  await assert.rejects(renderPdf(addon, { extension: 'pdf', source: source(Buffer.from('%PDF-1.4 not really')), ...limits }),
    { code: 'invalid-document', message: 'The file is not a readable PDF.' });
});

/** tool-office applied to a stand-in host with the real service, as the presets mount it. */
async function officeTools(t) {
  const root = new Context();
  const fork = root.plugin(OfficeKitIos);
  t.after(() => fork.dispose());
  await new Promise((resolve) => setImmediate(resolve));
  const kit = root.get('officeKit');
  assert.ok(kit, 'office-kit-ios provided no officeKit');

  const files = new Map([['/home/dsh/doc.pdf', doc], ['/home/dsh/notes.docx', Buffer.from('PK')]]);
  const tools = new Map();
  const services = {
    officeKit: kit,
    llm: { resolveModelInfo: async () => ({ inputModalities: ['text', 'image'] }) },
    attachments: {
      imageLimits: { maxImagesPerMessage: 20, maxImagePixels: 8_388_608, maxImageDimension: 8192, maxMessageImageBytes: 32 * 1024 * 1024, maxImageBytes: 8 * 1024 * 1024 },
      saveImages: async (list) => list.map((image, i) => ({ attachmentId: `a${i}`, mediaType: 'image/png', bytes: image.data.byteLength, width: 1, height: 1 })),
      isAttachmentError: () => false,
    },
  };
  const ctx = {
    on() {},
    get: (name) => services[name],
    tools: { register: (definition) => tools.set(definition.name, definition) },
    workingDirectory: { ensure: async () => '/home/dsh' },
    fs: {
      resolve: async (path) => ({ displayPath: path }),
      stat: async (target) => (files.has(target.displayPath) ? { type: 'file', version: '1', size: files.get(target.displayPath).byteLength } : undefined),
      readByteRange: async (target) => files.get(target.displayPath).subarray(0, 1),
      readBytes: async (target) => files.get(target.displayPath),
      processPath: (target) => target.displayPath,
      processPathFromHostPath: (path) => path,
    },
  };
  toolOffice.apply(ctx, toolOffice.Config({}));
  const agent = { session: { id: 's', requestHeader: () => ({ config: { provider: 'fish-pocket', model: 'deepseek-flash' } }) }, options: {} };
  const exec = { agent, signal: new AbortController().signal };
  return { call: (name, args) => tools.get(name).execute(args, exec) };
}

test('office_render reads a PDF the user sent instead of reporting the converter unavailable', { skip }, async (t) => {
  const { call } = await officeTools(t);
  const value = await call('office_render', { input: '/home/dsh/doc.pdf', pages: [1, 2] });
  assert.equal(value.operation, 'render');
  assert.equal(value.pageCount, 5);
  assert.equal(value.dpi, 144);
  assert.deepEqual(value.images.map(({ page }) => page), [1, 2]);
});

test('Office files say plainly that only PDFs render here, with tool-office\'s "tell the user" hint', { skip }, async (t) => {
  const { call } = await officeTools(t);
  const unavailable = /Only PDFs can be rendered on iOS; Word, Excel and PowerPoint files cannot be rendered, converted or recalculated here\. Tell the user/;
  await assert.rejects(call('office_render', { input: '/home/dsh/notes.docx' }), { message: unavailable });
  // Not "converted files are not available when the workspace is on a remote host": the output directory resolves.
  await assert.rejects(call('office_convert', { input: '/home/dsh/notes.docx', format: 'pdf' }), { message: unavailable });
});
