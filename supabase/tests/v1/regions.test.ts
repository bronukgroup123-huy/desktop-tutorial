import { assertEquals } from "jsr:@std/assert@1.0.19";
import { handle } from "../../functions/_shared/http.ts";
import { handleRegionGeometry, zoomForBbox } from "../../functions/_shared/v1/regions.ts";
import { mockDb, RL_OK } from "./mock-db.ts";

const ROW = {
  id: 10, slug: "kyivska", name: "Київська",
  bbox: [29.3, 49.2, 32.2, 51.6], center: [30.6, 50.4],
  geometry: { type: "MultiPolygon", coordinates: [] },
};

const run = (db: ReturnType<typeof mockDb>, url: string, headers: Record<string, string> = {}) =>
  handle((r) => handleRegionGeometry(r, { db }))(new Request(url, { headers }));

Deno.test("regions: /v1-regions/{slug}/geometry → кордон, bbox, центр, zoom", async () => {
  const db = mockDb({ ...RL_OK, "rpc.get_region_geometry": { data: ROW, error: null } });
  const res = await run(db, "http://localhost/v1-regions/kyivska/geometry");
  assertEquals(res.status, 200);
  const body = await res.json();
  assertEquals(body.data.slug, "kyivska");
  assertEquals(body.data.center, [30.6, 50.4]);
  assertEquals(typeof body.data.zoom, "number");
  assertEquals(res.headers.get("Cache-Control"), "public, max-age=86400");
  const p = db.calls.find((c) => c.key === "rpc.get_region_geometry")!.args[0] as Record<string, unknown>;
  assertEquals(p, { p_slug: "kyivska", p_tolerance: 0.005 });
});

Deno.test("regions: ETag → 304 Not Modified", async () => {
  const db = mockDb({ ...RL_OK, "rpc.get_region_geometry": { data: ROW, error: null } });
  const first = await run(db, "http://localhost/v1-regions/kyivska/geometry");
  const etag = first.headers.get("ETag")!;
  const second = await run(db, "http://localhost/v1-regions/kyivska/geometry", { "If-None-Match": etag });
  assertEquals(second.status, 304);
});

Deno.test("regions: невідомий slug → 404 region_not_found", async () => {
  const db = mockDb({ ...RL_OK, "rpc.get_region_geometry": { data: null, error: null } });
  const res = await run(db, "http://localhost/v1-regions/atlantis/geometry");
  assertEquals(res.status, 404);
  assertEquals((await res.json()).error, "region_not_found");
});

Deno.test("regions: некоректний slug / detail → 400", async () => {
  const db = mockDb(RL_OK);
  assertEquals((await run(db, "http://localhost/v1-regions/BAD!/geometry")).status, 400);
  assertEquals((await run(db, "http://localhost/v1-regions/kyivska/geometry?detail=ultra")).status, 400);
});

Deno.test("regions: detail=low → грубший допуск", async () => {
  const db = mockDb({ ...RL_OK, "rpc.get_region_geometry": { data: ROW, error: null } });
  await run(db, "http://localhost/v1-regions/kyivska/geometry?detail=low");
  const p = db.calls.find((c) => c.key === "rpc.get_region_geometry")!.args[0] as Record<string, unknown>;
  assertEquals(p.p_tolerance, 0.02);
});

Deno.test("regions: zoomForBbox — область вміщується в 5..12", () => {
  assertEquals(zoomForBbox([29.3, 49.2, 32.2, 51.6]), 6);
  assertEquals(zoomForBbox([30.4, 50.4, 30.6, 50.5]), 10);
  assertEquals(zoomForBbox([0, 0, 0.0001, 0.0001]), 12);
  assertEquals(zoomForBbox([-180, -90, 180, 90]), 5);
});

Deno.test("regions: відповідь містить адреси файлу лісів області", async () => {
  const db = mockDb({ ...RL_OK, "rpc.get_region_geometry": { data: ROW, error: null } });
  const body = await (await run(db, "http://localhost/v1-regions/kyivska/geometry")).json();
  assertEquals(body.data.forests, {
    meta_url: "https://github.com/bronukgroup123-huy/desktop-tutorial/releases/download/forests-data/forests-kyivska.json",
    data_url: "https://github.com/bronukgroup123-huy/desktop-tutorial/releases/download/forests-data/forests-kyivska.geojson.gz",
  });
  assertEquals(body.data.basemap, {
    meta_url: "https://github.com/bronukgroup123-huy/desktop-tutorial/releases/download/basemap-data/basemap-kyivska.json",
    data_url: "https://github.com/bronukgroup123-huy/desktop-tutorial/releases/download/basemap-data/basemap-kyivska.pmtiles",
  });
  assertEquals(body.data.trails, {
    meta_url: "https://github.com/bronukgroup123-huy/desktop-tutorial/releases/download/trails-data/trails-kyivska.json",
    data_url: "https://github.com/bronukgroup123-huy/desktop-tutorial/releases/download/trails-data/trails-kyivska.bin.gz",
  });
  const custom = await handle((r) => handleRegionGeometry(r, { db, forestsBaseUrl: "https://cdn.example/f/" }))(
    new Request("http://localhost/v1-regions/kyivska/geometry"),
  );
  assertEquals((await custom.json()).data.forests.meta_url, "https://cdn.example/f/forests-kyivska.json");
});

Deno.test("Ukraine aggregate requires JWT, registered Pro and bypasses neither cache nor scopes",async()=>{
 const url="http://localhost/v1-regions/geometry?all=true&level=low";
 const userId="11111111-1111-4111-8111-111111111111";
 const dto={bbox:[22,44,40,52],regions:[{...ROW,forests:"must not expose",geometry:{...ROW.geometry,picks:["fixture"]}}],source_label:"fixture",forests:["fixture"]};
 let entitled=true;
 const d=mockDb({...RL_OK,"rpc.get_ukraine_overview":()=>({data:entitled?dto:null,error:entitled?null:{message:"pro_required"}})});
 const wrapped=(guest=false)=>handle(r=>handleRegionGeometry(r,{db:d,verify:async()=>({id:userId,isAnonymous:guest})}));
 assertEquals((await wrapped()(new Request(url))).status,401);
 const hdr={Authorization:"Bearer fixture"};
 assertEquals((await wrapped(true)(new Request(url,{headers:hdr}))).status,403);
 assertEquals(d.calls.some(c=>c.key==="rpc.get_ukraine_overview"),false);
 const paid=await wrapped()(new Request(url,{headers:hdr}));
 assertEquals(paid.status,200);assertEquals(paid.headers.get("cache-control"),"no-store");
 const result=(await paid.json()).data;
 assertEquals(Object.keys(result).sort(),["bbox","regions","source_label"]);
 assertEquals(Object.keys(result.regions[0]).sort(),["geometry","id","name","slug"]);
 assertEquals(Object.keys(result.regions[0].geometry).sort(),["coordinates","type"]);
 assertEquals(d.calls.find(c=>c.key==="rpc.get_ukraine_overview")?.args[0],{p_user_id:userId});
 entitled=false;
 assertEquals((await wrapped()(new Request(url,{headers:{...hdr,"If-None-Match":"fixture"}}))).status,403);
 assertEquals((await wrapped()(new Request(url+"&region_id=1",{headers:hdr}))).status,400);
 assertEquals((await wrapped()(new Request(url.replace("level=low","level=high"),{headers:hdr}))).status,400);
});
Deno.test("Ukraine overview rejects overly large aggregate rather than dropping a region",async()=>{
 const d=mockDb({...RL_OK,"rpc.get_ukraine_overview":{error:null,data:{
   bbox:[22,44,40,52],regions:[{...ROW,geometry:{type:"Polygon",coordinates:[Array.from({length:40000},()=>[24,49])]}}],source_label:"fixture"
 }}});
 const r=await handle(x=>handleRegionGeometry(x,{db:d,verify:async()=>({id:"u",isAnonymous:false})}))(
   new Request("http://localhost/v1-regions/geometry?all=true&level=low",{headers:{Authorization:"Bearer fixture"}}));
 assertEquals(r.status,503);
});

Deno.test("regions: unsupported detail keys fail validation before geometry RPC", async () => {
  const db = mockDb({ ...RL_OK, "rpc.get_region_geometry": { data: ROW, error: null } });
  for (const url of [
    "http://localhost/v1-regions/kyivska/geometry?detail=constructor",
    "http://localhost/v1-regions/kyivska/geometry?detail=toString",
  ]) {
    assertEquals((await run(db, url)).status, 400);
  }
  assertEquals(db.calls.some(c => c.key === "rpc.get_region_geometry"), false);
});

Deno.test("regions: malformed path fails validation before geometry RPC", async () => {
  const db = mockDb({ ...RL_OK, "rpc.get_region_geometry": { data: ROW, error: null } });
  assertEquals((await run(db, "http://localhost/v1-regions/%E0%A4/geometry")).status, 400);
  assertEquals(db.calls.some(c => c.key === "rpc.get_region_geometry"), false);
});
