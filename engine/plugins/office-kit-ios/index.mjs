// ctx.officeKit for iOS, rendering PDFs only. The stock service runs LibreOffice
// Kit, which has no iOS build (ios.patch.yml turns it off), but the presets'
// tool-office stays registered and comes on whenever a skill named `office`
// loads. DS Bot ships one and tells the model that is how a PDF the user sent
// gets read, so without a service every office_render call failed with "The
// document converter is unavailable." A PDF needs no LibreOffice: CoreGraphics
// draws its pages (native/image/pdf.c), and this answers renderImages() for PDFs
// the way the stock service does: same selection rules, limits and messages.
//
// Word, Excel and PowerPoint files, conversion and recalculation still have no
// engine here and fail as `unavailable`, which tool-office turns into "tell the
// user". Only tool-office uses this: the stock service also serves the web
// UI's Office preview over Remote, which stays off as before.
import { Service } from '@deepseek-ai/cordis';
import { dshHomePath } from '@deepseek-ai/dsh-home-paths';
import { OfficeKitError } from '@deepseek-ai/dsh-office-kit';
import { imageBinding } from '../../shims/dsh-image.mjs';

/** The stock engine's resolution when a call names none. */
export const DEFAULT_DPI = 144;
/** The stock service's input limit; the whole PDF stays in memory while its pages are drawn. */
export const MAX_SOURCE_BYTES = 50 * 1024 * 1024;

const OFFICE_FILES = 'Only PDFs can be rendered on iOS; Word, Excel and PowerPoint files cannot be rendered, converted or recalculated here.';

/** Classified failure for what the addon reports. */
function nativeFailure(cause) {
  if (cause?.message === 'invalid') return new OfficeKitError('invalid-document', 'The file is not a readable PDF.', { cause });
  if (cause?.message === 'locked') return new OfficeKitError('invalid-document', 'The PDF is password-protected.', { cause });
  return new OfficeKitError('failed', `The PDF could not be rendered: ${cause?.message ?? cause}`, { cause });
}

/**
 * Render the selected pages of a PDF as PNG images, refusing a selection over the request's limits rather than
 * cutting it short, as the stock service does.
 * @param addon - the dsh_image addon.
 * @param request - an OfficeImagesRequest for a PDF.
 * @param signal - caller cancellation, checked between pages.
 * @returns an OfficeImagesResult.
 */
export async function renderPdf(addon, request, signal = new AbortController().signal) {
  signal.throwIfAborted();
  const { bytes } = await request.source.read(signal, MAX_SOURCE_BYTES);
  if (bytes.byteLength > MAX_SOURCE_BYTES) {
    throw new OfficeKitError('input-too-large', `The PDF is larger than ${MAX_SOURCE_BYTES} bytes.`);
  }
  const data = Buffer.from(bytes.buffer, bytes.byteOffset, bytes.byteLength);
  let sizes;
  try { sizes = await addon.pdfInfo(data); } catch (cause) { throw nativeFailure(cause); }
  const pageCount = sizes.length / 2;
  if (pageCount === 0) throw new OfficeKitError('invalid-document', 'The document contains no renderable pages.');

  const { maxImages, maxPixels, maxDimension, maxBytes } = request;
  const pages = request.pages ?? Array.from({ length: Math.min(pageCount, maxImages + 1) }, (_, i) => i + 1);
  if (pages.length > maxImages) {
    throw new OfficeKitError('output-too-large', `The selection has more than ${maxImages} pages, the most one render returns.`);
  }
  if (pages.some((page) => page > pageCount)) {
    throw new OfficeKitError('invalid-request', `Selected page lies outside the ${pageCount}-page document.`);
  }
  const dpi = request.dpi ?? DEFAULT_DPI;
  // Every page is sized before any is drawn, so an oversized one fails the call at once.
  const planned = pages.map((page) => {
    const points = { width: sizes[(page - 1) * 2], height: sizes[(page - 1) * 2 + 1] };
    if (!(points.width > 0 && points.height > 0)) throw new OfficeKitError('invalid-document', `Page ${page} cannot be read.`);
    const width = Math.ceil(points.width * dpi / 72 - 1e-9);
    const height = Math.ceil(points.height * dpi / 72 - 1e-9);
    if (width > maxDimension || height > maxDimension || width * height > maxPixels) {
      throw new OfficeKitError('output-too-large',
        `Page ${page} at ${dpi} DPI is ${width}x${height} pixels, above the ${maxDimension}-pixel side or ${maxPixels}-pixel limit.`);
    }
    return { page, width, height };
  });

  const images = [];
  let total = 0;
  for (const { page, width, height } of planned) {
    signal.throwIfAborted();
    let png;
    try { png = await addon.pdfPage(data, page, width, height); } catch (cause) { throw nativeFailure(cause); }
    total += png.byteLength;
    if (total > maxBytes) {
      throw new OfficeKitError('output-too-large', `The rendered images total more than ${maxBytes} bytes.`);
    }
    images.push({ png, width, height, page });
  }
  return { images, pageCount, dpi, missingFonts: [] };
}

export class IosOfficeKit extends Service {
  /** tool-office checks this resolves inside the filesystem before converting; conversion then fails as unavailable. */
  outputDirectory = dshHomePath('office-kit', 'outputs');
  // Not a #private field: cordis hands callers a Proxy of the service, and private fields do not pass through it.
  tail = Promise.resolve();

  constructor(ctx, addon) {
    super(ctx, 'officeKit');
    this.addon = addon;
  }

  /**
   * Render PDF pages as PNG images; other documents fail as unavailable.
   * @param request - an OfficeImagesRequest.
   * @param signal - caller cancellation.
   */
  async renderImages(request, signal) {
    if (request.extension !== 'pdf') throw new OfficeKitError('unavailable', OFFICE_FILES);
    // One document at a time: the engine lives inside the app's memory limit, and office_render may run in parallel.
    const run = this.tail.then(() => renderPdf(this.addon, request, signal));
    this.tail = run.catch(() => {});
    return run;
  }

  async convert() { throw new OfficeKitError('unavailable', OFFICE_FILES); }

  async convertTo() { throw new OfficeKitError('unavailable', OFFICE_FILES); }

  async recalculate() { throw new OfficeKitError('unavailable', OFFICE_FILES); }
}

export default function OfficeKitIos(ctx) {
  const addon = imageBinding();
  if (addon === null) {
    ctx.logger.debug('no dsh_image addon; office_render stays unavailable');
    return;
  }
  ctx.plugin(class extends IosOfficeKit {
    constructor(serviceCtx) { super(serviceCtx, addon); }
  });
}
