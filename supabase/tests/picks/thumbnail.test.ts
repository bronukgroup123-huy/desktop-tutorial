import { assert, assertEquals, assertRejects, assertThrows } from "jsr:@std/assert@1.0.19";
import { ImageMagick, MagickFormat, MagickImageInfo, MagickReadSettings } from "npm:@imagemagick/magick-wasm@0.0.47";
import { detectImageFormatFromBytes, type ImageFormat } from "../../functions/_shared/picks/image.ts";
import { PRIVATE_THUMB_BYTES, privateThumbnail } from "../../functions/_shared/picks/thumbnail.ts";
import { buildJpeg, pngChunk, buildPng, buildWebp, vp8x } from "./fixtures.ts";

// Generated 64×48 RGB fixtures, no external media. The real helper initializes
// the restricted coder policy first; no fixture encoder may initialize WASM ahead of it.
const fixtures = [
  "/9j/4AAQSkZJRgABAQAAAQABAAD/2wBDAAgGBgcGBQgHBwcJCQgKDBQNDAsLDBkSEw8UHRofHh0aHBwgJC4nICIsIxwcKDcpLDAxNDQ0Hyc5PTgyPC4zNDL/2wBDAQkJCQwLDBgNDRgyIRwhMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjL/wAARCAAwAEADASIAAhEBAxEB/8QAHwAAAQUBAQEBAQEAAAAAAAAAAAECAwQFBgcICQoL/8QAtRAAAgEDAwIEAwUFBAQAAAF9AQIDAAQRBRIhMUEGE1FhByJxFDKBkaEII0KxwRVS0fAkM2JyggkKFhcYGRolJicoKSo0NTY3ODk6Q0RFRkdISUpTVFVWV1hZWmNkZWZnaGlqc3R1dnd4eXqDhIWGh4iJipKTlJWWl5iZmqKjpKWmp6ipqrKztLW2t7i5usLDxMXGx8jJytLT1NXW19jZ2uHi4+Tl5ufo6erx8vP09fb3+Pn6/8QAHwEAAwEBAQEBAQEBAQAAAAAAAAECAwQFBgcICQoL/8QAtREAAgECBAQDBAcFBAQAAQJ3AAECAxEEBSExBhJBUQdhcRMiMoEIFEKRobHBCSMzUvAVYnLRChYkNOEl8RcYGRomJygpKjU2Nzg5OkNERUZHSElKU1RVVldYWVpjZGVmZ2hpanN0dXZ3eHl6goOEhYaHiImKkpOUlZaXmJmaoqOkpaanqKmqsrO0tba3uLm6wsPExcbHyMnK0tPU1dbX2Nna4uPk5ebn6Onq8vP09fb3+Pn6/9oADAMBAAIRAxEAPwDNooorxjjCiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooA//2Q==",
  "iVBORw0KGgoAAAANSUhEUgAAAEAAAAAwCAIAAAAuKetIAAAAU0lEQVR4nO3PQQ3AIADAQEAXSpCD8ongcVnSU9DOc/f4s6UDXjWgNaA1oDWgNaA1oDWgNaA1oDWgNaA1oDWgNaA1oDWgNaA1oDWgNaA1oDWgNaB9glABeDIXJmIAAAAASUVORK5CYII=",
  "UklGRkwAAABXRUJQVlA4IEAAAACwAwCdASpAADAAPm02mEkkIqKhIqgAgA2JZwDTjoAAFVmdCbTFAAD+5fo/+LWtwtLD9T7+A8F7pZfkgpEAAAAA",
].map(data => Uint8Array.from(atob(data), c => c.charCodeAt(0)));

Deno.test("thumbnail: real JPEG, PNG and WebP decode into bounded metadata-free JPEG", async () => {
  for (const [i, type] of (["jpeg", "png", "webp"] as const satisfies readonly ImageFormat[]).entries()) {
    const output = await privateThumbnail(fixtures[i], type);
    assert(output.length <= PRIVATE_THUMB_BYTES);
    assert(output.length > 100);
    assertEquals(detectImageFormatFromBytes(output), "jpeg");
    const info = MagickImageInfo.create(output, new MagickReadSettings({ format: MagickFormat.Jpeg }));
    assertEquals([info.width, info.height], [64, 48]);
    assert(!new TextDecoder().decode(output).includes("Exif"));
  }
  // Non-raster coder must not be available in the initialized WASM instance.
  assertThrows(() => ImageMagick.read("logo:", () => undefined));
});

Deno.test("thumbnail: malformed, animated and excessive images are refused", async () => {
  await assertRejects(() => privateThumbnail(buildJpeg(), "jpeg"));
  const png = buildPng([pngChunk("acTL", new Uint8Array(8))]);
  new DataView(png.buffer).setUint32(16, 100);
  new DataView(png.buffer).setUint32(20, 100);
  await assertRejects(() => privateThumbnail(png, "png"));
  await assertRejects(() => privateThumbnail(buildWebp([vp8x(2)]), "webp"));
  const big = buildPng();
  new DataView(big.buffer).setUint32(16, 100_000);
  new DataView(big.buffer).setUint32(20, 100_000);
  await assertRejects(() => privateThumbnail(big, "png"));
});

function u32(n: number): Uint8Array {
  const bytes = new Uint8Array(4);
  new DataView(bytes.buffer).setUint32(0, n);
  return bytes;
}
function join(...parts: Uint8Array[]): Uint8Array {
  const result = new Uint8Array(parts.reduce((n, p) => n + p.length, 0));
  let offset = 0;
  for (const part of parts) { result.set(part, offset); offset += part.length; }
  return result;
}
function chunk(name: string, bytes: Uint8Array): Uint8Array {
  const data = join(new TextEncoder().encode(name), bytes);
  let crc = 0xffffffff;
  for (const byte of data) {
    crc ^= byte;
    for (let bit = 0; bit < 8; bit++) crc = (crc >>> 1) ^ (crc & 1 ? 0xedb88320 : 0);
  }
  return join(u32(bytes.length), data, u32((crc ^ 0xffffffff) >>> 0));
}

Deno.test("thumbnail: high-entropy 1000×1000 RGB PNG stays within the budget", async () => {
  const width = 1000, height = 1000;
  const stride = width * 3 + 1;
  const rgb = new Uint8Array(stride * height);
  let random = 77;
  for (let y = 0; y < height; y++) {
    for (let x = 1; x < stride; x++) {
      random = (Math.imul(random, 1664525) + 1013904223) | 0;
      rgb[y * stride + x] = random >>> 24;
    }
  }
  const compressed = new Uint8Array(await new Response(
    new Blob([rgb]).stream().pipeThrough(new CompressionStream("deflate")),
  ).arrayBuffer());
  const input = join(
    new Uint8Array([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]),
    chunk("IHDR", join(u32(width), u32(height), new Uint8Array([8, 2, 0, 0, 0]))),
    chunk("IDAT", compressed), chunk("IEND", new Uint8Array()),
  );
  const t = performance.now();
  const result = await privateThumbnail(input, "png");
  assert(input.length > 1_000_000 && input.length < 5 * 1024 * 1024);
  assert(result.length <= PRIVATE_THUMB_BYTES && result.length > 100);
  const info = MagickImageInfo.create(result, new MagickReadSettings({ format: MagickFormat.Jpeg }));
  assert(info.width <= 480 && info.height <= 480 && info.width === info.height);
  console.log("Synthetic image size", input.length, result.length, "milliseconds", Math.round(performance.now() - t));
});
