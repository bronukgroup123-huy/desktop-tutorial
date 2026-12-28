import { assertEquals } from 'jsr:@std/assert@1.0.19';
import { parseEwkbPoint } from '../functions/_shared/ewkb.ts';

const EWKB_30_5__50_4 = '0101000020E61000000000000000803E403333333333334940';

Deno.test('parseEwkbPoint — geography з PostgREST (EWKB-hex)', () => {
  assertEquals(parseEwkbPoint(EWKB_30_5__50_4), { lat: 50.4, lng: 30.5 });
  // без SRID
  assertEquals(parseEwkbPoint('01010000000000000000803E403333333333334940'), { lat: 50.4, lng: 30.5 });
  // не точка (LineString), обрізаний і не-hex рядки
  assertEquals(parseEwkbPoint('0102000020E61000000000000000803E403333333333334940'), null);
  assertEquals(parseEwkbPoint('0101000020E6100000'), null);
  assertEquals(parseEwkbPoint('zz01000020E61000000000000000803E403333333333334940'), null);
});
