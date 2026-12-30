import {assert,assertEquals} from "jsr:@std/assert@1.0.19";
import {fetchGrid,gridCells,gridKey,loadGrid,parseGrid,shapeExtendedWeather} from "../../functions/_shared/forecast/weather-grid.ts";
import {buildSeries,fetchWeatherSeries} from "../../functions/_shared/forecast/weather.ts";
import {weatherCell,kyivDate} from "../../functions/_shared/forecast/weather-cache.ts";
import {openMeteoUrl} from "../../functions/_shared/forecast/open-meteo.ts";
import {mockDb} from "../v1/mock-db.ts";

const now=new Date("2026-12-28T14:00:00Z");
const bbox:[number,number,number,number]=[24,49.8,24.1,49.9];
const dates=Array.from({length:37},(_,i)=>new Date(Date.UTC(2026,11,28)+(i-30)*86400000).toISOString().slice(0,10));
const each=(x:number)=>dates.map(()=>x);
const response=(soil=true)=>({
  elevation:300,daily:{time:dates,temperature_2m_max:each(12),temperature_2m_min:each(6),precipitation_sum:each(4)},
  hourly:{time:dates.flatMap(d=>[d+"T00:00",d+"T01:00"]),
    temperature_2m:dates.flatMap(()=>[9,9]),relative_humidity_2m:dates.flatMap(()=>[80,80]),
    pressure_msl:dates.flatMap(()=>[1012,1009]),soil_moisture_0_to_7cm:dates.flatMap(()=>soil?[0.3,0.3]:[null,null]),
    soil_temperature_6cm:dates.flatMap(()=>soil?[10,10]:[null,null])},
});
Deno.test("3×3 and 5×5 closed GeoJSON polygons, north up",()=>{
  for(const size of [5,10]){
    const cells=gridCells(bbox,size),grid=size===5?3:5;
    assertEquals(cells.length,grid*grid);
    assert(cells[0].lat>cells.at(-1)!.lat);
    for(const c of cells){assertEquals(c.ring[0],c.ring[4]);assert(c.ring.every(([x,y])=>x>=bbox[0]-1e-8&&x<=bbox[2]+1e-8&&y>=bbox[1]-1e-8&&y<=bbox[3]+1e-8));}
  }
});
Deno.test("one batched provider request, including 25 locations, no retries",async()=>{
  let calls=0;
  const cells=gridCells(bbox,10);
  const data=await fetchGrid(cells,now,async(url)=>{
    calls++;
    const q=new URL(url);
    assertEquals(q.searchParams.get("latitude")!.split(",").length,25);
    assertEquals(q.searchParams.get("longitude")!.split(",").length,25);
    assertEquals(q.searchParams.get("past_days"),"30");
    return new Response(JSON.stringify(cells.map(()=>response())));
  });
  assertEquals(calls,1);assert(data);
  assertEquals(data.points.length,25);
  const fail=await fetchGrid(cells,now,()=>{calls++;return Promise.resolve(new Response("",{status:503}));});
  assertEquals(fail,null);assertEquals(calls,2);
});
Deno.test("cache hit is zero provider calls; cache-only view never fetches",async()=>{
  const grid=parseGrid(Array.from({length:9},()=>response()),9,now)!;let calls=0;
  const d=mockDb({"weather_cache.select":({filters})=>({data:filters[0][1]===gridKey(49.84,24.03,5)?{payload:grid,fetched_at:now.toISOString()}:null,error:null})});
  const result=await loadGrid(d,49.84,24.03,5,bbox,now,{allowFetch:true,fetcher:async()=>{calls++;return grid;}});
  assert(result.cached);assert(result.center.cached);assertEquals(calls,0);
  const empty=mockDb();
  const cachedOnly=await loadGrid(empty,49.84,24.03,5,bbox,now,{allowFetch:false,fetcher:async()=>{calls++;return grid;}});
  assertEquals(cachedOnly.grid,null);assertEquals(calls,0);
  const miss=await loadGrid(empty,49.84,24.03,5,bbox,now,{allowFetch:true,fetcher:async()=>{calls++;return grid;}});
  assertEquals(calls,1);assert(miss.center.series);assert(!miss.cached);
  assert(empty.calls.some(c=>c.key==="weather_cache.upsert"));
});
Deno.test("invalid provider grid denied and missing soil explicitly unknown",()=>{
  assertEquals(parseGrid([response()],9,now),null);
  const bad=response();bad.daily.temperature_2m_max.pop();
  assertEquals(parseGrid(Array.from({length:9},()=>bad),9,now),null);
  const g=parseGrid(Array.from({length:9},()=>response(false)),9,now)!;
  const v=shapeExtendedWeather(g,gridCells(bbox,5),[]);
  assertEquals(v.metrics[0].label,"120 мм");
  assertEquals(v.metrics[1].label,"Немає даних");
  assertEquals(v.metrics[2].label,"Немає даних");
  assertEquals(v.history.length,30);
  assertEquals(v.layers.length,3);
  assertEquals(v.layers[1].geojson.features[0].properties.color,"#9CA3AF");
  assertEquals(v.layers[2].geojson.features[0].properties.label,"Немає даних про ліс");
});
Deno.test("customer key is only sent to fixed provider; query cannot override it",()=>{
  const q=new URLSearchParams({latitude:"50",apikey:"ignored"});
  const free=new URL(openMeteoUrl("forecast",q,""));
  assertEquals(free.hostname,"api.open-meteo.com");assertEquals(free.searchParams.has("apikey"),false);
  const paid=new URL(openMeteoUrl("forecast",q,"fixture"));
  assertEquals(paid.hostname,"customer-api.open-meteo.com");assertEquals(paid.searchParams.get("apikey"),"fixture");
});

Deno.test("failed grid request reuses fresh point cache before new provider requests",async()=>{
  const g=parseGrid(Array.from({length:9},()=>response()),9,now)!;
  const d=mockDb({"weather_cache.select":({filters})=>({data:String(filters[0][1]).startsWith("grid:")?null:
    {payload:g.points[0].series,fetched_at:now.toISOString()},error:null})});
  let calls=0, pointCalls=0;
  const options={allowFetch:true,fetcher:async()=>{calls++;return null;},centerFetcher:async()=>{pointCalls++;return null;}};
  const result=await loadGrid(d,49.84,24.03,5,bbox,now,options);
  assertEquals(calls,1);assertEquals(pointCalls,0);assertEquals(result.grid,null);assert(result.center.series);assert(result.center.cached);
});

Deno.test("failed grid with empty cache fetches one center series with standard retry; cache-only view never fetches",async()=>{
  // A mocked HTTP response for the actual Kyiv day, including the full standard horizon.
  const current=new Date();
  const today=kyivDate(current);
  const actualDates=dates.map((_,i)=>new Date(Date.parse(today+"T00:00:00Z")+(i-30)*86400000).toISOString().slice(0,10));
  const data=response();
  data.daily.time=actualDates;
  data.hourly.time=actualDates.flatMap(d=>[d+"T00:00",d+"T01:00"]);
  let gridCalls=0,pointCalls=0;
  const center=weatherCell(49.84,24.03);
  const options={
    allowFetch:true,
    fetcher:async()=>{gridCalls++;return null;},
    centerFetcher:(lat:number,lng:number)=>fetchWeatherSeries(lat,lng,async(url)=>{
      pointCalls++;
      const q=new URL(url);
      assertEquals(Number(q.searchParams.get("latitude")),center.lat);
      assertEquals(Number(q.searchParams.get("longitude")),center.lng);
      return pointCalls===1?new Response("",{status:503}):new Response(JSON.stringify(data));
    },{attemptMs:1000,totalMs:3000}),
  };
  const d=mockDb();
  const cacheOnly=await loadGrid(d,49.84,24.03,5,bbox,current,{...options,allowFetch:false});
  assertEquals(cacheOnly.center.series,null);assertEquals(gridCalls,0);assertEquals(pointCalls,0);
  const fallback=await loadGrid(d,49.84,24.03,5,bbox,current,options);
  assertEquals(gridCalls,1);assertEquals(pointCalls,2);
  assertEquals(fallback.grid,null);assert(!fallback.center.cached);
  assertEquals(fallback.center.series?.dates,actualDates);
  assertEquals(fallback.center.series?.precip[30],4);
  assert(d.calls.some(c=>c.key==="weather_cache.upsert" &&
    (c.args[0] as {cell_key:string}).cell_key===center.key));
});

Deno.test("grid fallback preserves a valid partial standard weather horizon",async()=>{
  const raw=response();
  // Missing final forecast day: standard point weather keeps today and known days.
  raw.daily.temperature_2m_max.pop();
  raw.hourly.time=raw.hourly.time.slice(0,-2);
  const series=buildSeries(raw as unknown as Parameters<typeof buildSeries>[0],30,now)!;
  assertEquals(series.dates.length,36);
  const d=mockDb();
  let calls=0;
  const options={allowFetch:true,fetcher:async()=>null,centerFetcher:async()=>{calls++;return series;}};
  const fresh=await loadGrid(d,49.84,24.03,5,bbox,now,options);
  assertEquals(calls,1);assertEquals(fresh.center.series?.dates.length,36);
  const cached=mockDb({"weather_cache.select":({filters})=>({data:String(filters[0][1]).startsWith("grid:")?null:
    {payload:series,fetched_at:now.toISOString()},error:null})});
  const reused=await loadGrid(cached,49.84,24.03,5,bbox,now,options);
  assertEquals(calls,1);assert(reused.center.cached);assertEquals(reused.center.series?.dates.length,36);
});
