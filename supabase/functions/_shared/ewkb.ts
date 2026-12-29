/** Точка з EWKB у hex — саме так PostgREST віддає колонки типу geography. */
export function parseEwkbPoint(hex: string): { lat: number; lng: number } | null {
  if (hex.length < 42 || hex.length % 2 !== 0 || !/^[0-9a-f]+$/i.test(hex)) return null;
  const bytes = new Uint8Array(hex.length / 2);
  for (let i = 0; i < bytes.length; i++) bytes[i] = parseInt(hex.slice(i * 2, i * 2 + 2), 16);
  const view = new DataView(bytes.buffer);
  const little = bytes[0] === 1;
  const type = view.getUint32(1, little);
  if ((type & 0xff) !== 1) return null; // не Point
  const offset = (type & 0x20000000) !== 0 ? 9 : 5; // з SRID чи без
  if (offset + 16 > bytes.length) return null;
  const lng = view.getFloat64(offset, little);
  const lat = view.getFloat64(offset + 8, little);
  return Number.isFinite(lat) && Number.isFinite(lng) ? { lat, lng } : null;
}
