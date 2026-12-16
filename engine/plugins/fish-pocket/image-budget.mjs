// The stock pi-ai adapter batches count overflows, but on a byte overflow it
// removes only enough images to fit. In a long conversation that changes the
// prefix at the oldest retained image almost every time a photo is added.
import { IMAGE_OFFLOAD_REQUIRED_CODE, LlmError, requiredImageOffload } from '@deepseek-ai/dsh-llm';

export const MAX_IMAGE_BYTES = 20 * 1024 * 1024;
const KEEP_IMAGE_BYTES = 15 * 1024 * 1024;

// Observe the versions pi-ai already reads. Original attachment sizes can be
// very different. Keep only lengths, scoped to this request, never image data.
export function measuredAttachments(attachments, sizes) {
  return {
    imageHostPath: (ref) => attachments.imageHostPath(ref),
    async readImageRequest(ref, ...args) {
      const image = await attachments.readImageRequest(ref, ...args);
      if (Number.isSafeInteger(image.bytes)) sizes.set(ref.attachmentId, image.bytes);
      return image;
    },
  };
}

// Let DSH record its normal image/offload event and retry. Change only the
// number of oldest occurrences it selects, before anything goes on the wire.
export function batchImageOffload(error, messages, sizes) {
  if (!(error instanceof LlmError) || error.failure.code !== IMAGE_OFFLOAD_REQUIRED_CODE) return error;
  const minimum = error.failure.offloadImages;
  if (!minimum || !sizes.size) return error;

  // Only take extra images from completed turns. Context notes also have
  // role 'user', and an assistant calling tools hasn't finished the turn.
  const lastReply = messages.findLastIndex((message) => message.role === 'assistant'
    && !message.content.some((block) => block.type === 'tool-call'));
  let older = 0;
  for (const [index, message] of messages.entries()) {
    for (const block of message.content) {
      if (block.type !== 'image' || block.offloaded) continue;
      if (!sizes.has(block.attachment.attachmentId)) return error;
      if (index < lastReply) older++;
    }
  }
  if (older <= minimum) return error;

  // Use the same base64 padding, repeated references and already offloaded
  // positions as the adapter. A count-only overflow keeps its usual batch.
  const remove = (maxBytes) => requiredImageOffload(messages, { representation: 'base64', maxBytes },
    (block) => sizes.get(block.attachment.attachmentId));
  if (!remove(MAX_IMAGE_BYTES)) return error;
  const offloadImages = Math.min(older, remove(KEEP_IMAGE_BYTES));
  if (offloadImages <= minimum) return error;
  return new LlmError(
    `Fish Pocket request images exceed the byte budget; offloading ${offloadImages} oldest images to leave room for new ones.`,
    IMAGE_OFFLOAD_REQUIRED_CODE, { offloadImages, cause: error },
  );
}
