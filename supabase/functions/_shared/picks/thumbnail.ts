// ADR-019: retain only a bounded JPEG preview of a new private find on the server.
// ImageMagick WASM is the codec documented for Supabase Edge Functions; native
// image libraries and paid per-image transformations are not used.
import {
  ConfigurationFiles,
  ImageMagick,
  initializeImageMagick,
  MagickFormat,
  MagickImageInfo,
  MagickReadSettings,
  ResourceLimits,
} from "npm:@imagemagick/magick-wasm@0.0.47";
import { detectImageFormatFromBytes, type ImageFormat, MAX_PHOTO_BYTES } from "./image.ts";

export const PRIVATE_THUMB_BYTES = 30 * 1024;
const MAX_AXIS = 4096;
const MAX_PIXELS = 4_000_000;
export class ThumbnailUnavailable extends Error {}

let initialization: Promise<void> | undefined;
function ready(): Promise<void> {
  return initialization ??= (async () => {
    try {
      // The package exports the x86 wasm as this exact subpath (not the x64 copy).
      const wasm = await Deno.readFile(new URL(import.meta.resolve("npm:@imagemagick/magick-wasm@0.0.47/magick.wasm")));
      const config = ConfigurationFiles.default;
      // Defense in depth: the upstream WASM also disables MVG/MSL. Keep its
      // defaults and permit only our three raster coders, no delegates.
      config.policy.data = config.policy.data.replace("</policymap>", `
        <policy domain="delegate" rights="none" pattern="*" />
        <policy domain="coder" rights="none" pattern="*" />
        <policy domain="coder" rights="read | write" pattern="JPEG" />
        <policy domain="coder" rights="read" pattern="PNG" />
        <policy domain="coder" rights="read" pattern="WEBP" />
      </policymap>`);
      await initializeImageMagick(wasm, config);
      ResourceLimits.width = BigInt(MAX_AXIS);
      ResourceLimits.height = BigInt(MAX_AXIS);
      ResourceLimits.area = BigInt(MAX_PIXELS);
      ResourceLimits.memory = 96n * 1024n * 1024n;
      ResourceLimits.maxMemoryRequest = 64n * 1024n * 1024n;
      ResourceLimits.maxProfileSize = 1024n * 1024n;
      ResourceLimits.disk = 0n;
      // ImageMagick counts a single ordinary image against this sentinel twice.
      // Animated PNG/WebP are separately rejected before the decoder.
      ResourceLimits.listLength = 2n;
    } catch {
      throw new ThumbnailUnavailable("Photo codec unavailable");
    }
  })().catch((error) => {
    initialization = undefined;
    throw error;
  });
}

function checkDimensions(width: number, height: number): void {
  if (!Number.isInteger(width) || !Number.isInteger(height) ||
    width < 1 || height < 1 || width > MAX_AXIS || height > MAX_AXIS ||
    width * height > MAX_PIXELS) throw new Error("Photo dimensions");
}

/** Bound container structure, reject animated PNG/WebP before invoking the codec. */
function checkContainer(bytes: Uint8Array, format: ImageFormat): void {
  if (bytes.length < 12 || bytes.length > MAX_PHOTO_BYTES || detectImageFormatFromBytes(bytes) !== format) {
    throw new Error("Photo format");
  }
  const view = new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength);
  const tag = (offset: number) => String.fromCharCode(...bytes.subarray(offset, offset + 4));
  if (format === "png") {
    if (bytes.length < 33 || tag(12) !== "IHDR" || view.getUint32(8) !== 13) throw new Error("Photo format");
    checkDimensions(view.getUint32(16), view.getUint32(20));
    let offset = 8;
    let end = false;
    while (offset + 12 <= bytes.length) {
      const length = view.getUint32(offset);
      const type = tag(offset + 4);
      if (offset + 12 + length > bytes.length || ["acTL", "fcTL", "fdAT"].includes(type)) {
        throw new Error("Unsupported photo container");
      }
      offset += 12 + length;
      if (type === "IEND") {
        end = true;
        break;
      }
    }
    if (!end) throw new Error("Photo format");
  } else if (format === "webp") {
    const end = view.getUint32(4, true) + 8;
    if (end !== bytes.length) throw new Error("Photo format");
    let offset = 12;
    while (offset + 8 <= end) {
      const length = view.getUint32(offset + 4, true);
      const type = tag(offset);
      if (offset + 8 + length + (length & 1) > end || type === "ANIM" || type === "ANMF") {
        throw new Error("Unsupported photo container");
      }
      if (type === "VP8X") {
        if (length !== 10 || (bytes[offset + 8] & 2) !== 0) throw new Error("Unsupported photo container");
        const w = offset + 12;
        checkDimensions(
          1 + bytes[w] + bytes[w + 1] * 256 + bytes[w + 2] * 65536,
          1 + bytes[w + 3] + bytes[w + 4] * 256 + bytes[w + 5] * 65536,
        );
      }
      offset += 8 + length + (length & 1);
    }
    if (offset !== end) throw new Error("Photo format");
  }
}

/** Input has already had EXIF checked; only the stripped image reaches the codec.
 * Apply preserved JPEG orientation to pixels, then remove all output metadata.
 * Never return the uploaded original when encoding fails. */
export async function privateThumbnail(bytes: Uint8Array, format: ImageFormat): Promise<Uint8Array> {
  checkContainer(bytes, format);
  await ready();
  const fmt = { jpeg: MagickFormat.Jpeg, png: MagickFormat.Png, webp: MagickFormat.WebP }[format];
  const settings = new MagickReadSettings({ format: fmt });
  // Read only header dimensions before allocating a full decoded image.
  const info = MagickImageInfo.create(bytes, settings);
  checkDimensions(info.width, info.height);
  return ImageMagick.read(bytes, settings, (image) => {
    checkDimensions(image.width, image.height);
    image.autoOrient();
    image.strip();
    for (const max of [480, 360, 240, 160, 96]) {
      const ratio = Math.min(1, max / Math.max(image.width, image.height));
      if (ratio < 1) image.resize(Math.max(1, Math.round(image.width * ratio)), Math.max(1, Math.round(image.height * ratio)));
      for (const quality of [78, 60, 42]) {
        image.quality = quality;
        const output = image.write(MagickFormat.Jpeg, (data) => Uint8Array.from(data));
        if (output.length <= PRIVATE_THUMB_BYTES && detectImageFormatFromBytes(output) === "jpeg") return output;
      }
    }
    throw new Error("Photo preview budget");
  });
}
