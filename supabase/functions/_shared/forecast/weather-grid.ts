// One batched forecast request for a saved area's 3×3 / 5×5 sampling grid.
import {openMeteoUrl} from "./open-meteo.ts";
import { buildSeries, fetchWeatherSeries, computeGDD, computeDaysAfterRain, pressureTrendFromDiff, type OpenMeteoResponse, type WeatherSeries } from "./weather.ts";
import { kyivDate, WEATHER_TTL_MS, weatherCell, type CachedSeries } from "./weather-cache.ts";
import { forestTypeStyle } from "../v1/forest-styles.ts";
import { reliefOf, type Terrain } from "./terrain.ts";

export type Bbox = [number,number,number,number];
export interface GridCell { index:number; lat:number; lng:number; ring:number[][] }
interface GridPoint {
  series: WeatherSeries; elevation: number|null;
  observedSoilT: boolean[]; observedPressure: boolean[];
}
export interface WeatherGrid { version:1; today:string; points:GridPoint[]; fetchedAt:string }
export interface GridResult {grid:WeatherGrid|null; center:CachedSeries; terrain:Terrain|null; cached:boolean}
// deno-lint-ignore no-explicit-any
export type GridDb = { from(table:string):any };
type FetchFn=(url:string, init?:RequestInit)=>Promise<Response>;
const finite=(x:unknown): x is number => typeof x==="number" && Number.isFinite(x);
const round=(n:number,d=1)=>Math.round(n*10**d)/10**d;

export function gridCells(bbox:Bbox,size:number):GridCell[] {
  const [west,south,east,north]=bbox;
  if (![5,10].includes(size)||!bbox.every(finite)||west>=east||south>=north||west<-180||east>180||south<-90||north>90) throw new Error("invalid area grid");
  const n=size===5?3:5, dx=(east-west)/n,dy=(north-south)/n;
  return Array.from({length:n*n},(_,index)=>{
    const x=index%n,y=Math.floor(index/n);
    const l=west+x*dx,r=west+(x+1)*dx,b=north-(y+1)*dy,t=north-y*dy;
    return {index,lat:(b+t)/2,lng:(l+r)/2,ring:[[l,b],[r,b],[r,t],[l,t],[l,b]]};
  });
}
export const gridKey=(lat:number,lng:number,size:number)=>`grid:${lat.toFixed(4)}:${lng.toFixed(4)}:${size}`;

function validSeries(s:unknown,today:string,requireFull=true):s is WeatherSeries {
  const a=s as WeatherSeries|null;
  if (!a||a.version!==3||a.today!==today||!Array.isArray(a.dates)||a.dates[30]!==today) return false;
  // The grid requires all 37 days; the standard point forecast may end early
  // when later forecast days are missing, while today's weather remains usable.
  const n=a.dates.length;
  if (n<31||n>37||(requireFull&&n!==37)) return false;
  const start=new Date(today+"T00:00:00Z").getTime()-30*86400000;
  if (!a.dates.every((d,i)=>d===new Date(start+i*86400000).toISOString().slice(0,10))) return false;
  return [a.precip,a.tmax,a.tmin,a.tmean,a.humidity,a.soilT,a.pressureStart,a.pressureEnd].every(a=>Array.isArray(a)&&a.length===n&&a.every(finite)) &&
    a.precip.every(x=>x>=0)&&Array.isArray(a.soil)&&a.soil.length===n&&a.soil.every(x=>x===null||(finite(x)&&x>=0&&x<=1));
}

export function parseGrid(raw:unknown,count:number,now:Date):WeatherGrid|null {
  if (!Array.isArray(raw)||raw.length!==count) return null;
  const today=kyivDate(now),points:GridPoint[]=[];
  for (const item of raw) {
    const d=item as OpenMeteoResponse & {elevation?:unknown};
    if (!d?.daily||![d.daily.temperature_2m_max,d.daily.temperature_2m_min,d.daily.precipitation_sum]
      .every(a=>Array.isArray(a)&&a.length===37&&a.every(finite))) return null;
    const series=buildSeries(d,30,now);
    if (!validSeries(series,today)) return null;
    const observed=(values:number[]|undefined,min=1)=>series.dates.map(day=>
      (d.hourly?.time??[]).filter((t,i)=>String(t).startsWith(day+"T")&&finite(values?.[i])).length>=min);
    points.push({series,elevation:finite(d.elevation)?d.elevation:null,
      observedSoilT:observed(d.hourly?.soil_temperature_6cm??d.hourly?.soil_temperature_0_to_7cm),
      observedPressure:observed(d.hourly?.pressure_msl,2)});
  }
  return {version:1,today,points,fetchedAt:now.toISOString()};
}
function validGrid(v:unknown,count:number,today:string):v is WeatherGrid {
  const g=v as WeatherGrid|null;
  return !!g&&g.version===1&&g.today===today&&typeof g.fetchedAt==="string"&&Number.isFinite(Date.parse(g.fetchedAt))&&
    Array.isArray(g.points)&&g.points.length===count&&g.points.every(p=>!!p&&validSeries(p.series,today)&&
      (p.elevation===null||finite(p.elevation))&&[p.observedSoilT,p.observedPressure].every(a=>Array.isArray(a)&&a.length===37&&a.every(x=>typeof x==="boolean")));
}
export async function fetchGrid(cells:GridCell[],now:Date,fetchFn:FetchFn=fetch):Promise<WeatherGrid|null> {
  const url=openMeteoUrl("forecast",new URLSearchParams({
    latitude:cells.map(p=>p.lat.toFixed(4)).join(","),longitude:cells.map(p=>p.lng.toFixed(4)).join(","),
    hourly:"temperature_2m,relative_humidity_2m,precipitation,pressure_msl,soil_moisture_0_to_7cm,soil_temperature_6cm,weather_code",
    daily:"temperature_2m_max,temperature_2m_min,precipitation_sum,weather_code,sunrise,sunset,daylight_duration",
    past_days:"30",forecast_days:"7",timezone:"Europe/Kyiv",
  }));
  // Exactly one request; no per-cell fallbacks or retry fanout.
  try {
    const r=await fetchFn(url,{signal:AbortSignal.timeout(12000),redirect:"error"});
    if (!r.ok) {await r.body?.cancel();return null;}
    return parseGrid(await r.json(),cells.length,now);
  } catch {return null;}
}
async function cacheRead(db:GridDb,key:string,now:Date):Promise<unknown|null> {
  try {
    const {data,error}=await db.from("weather_cache").select("payload,fetched_at").eq("cell_key",key).maybeSingle();
    const age=now.getTime()-Date.parse(data?.fetched_at??"");
    return !error&&data&&Number.isFinite(age)&&age>=0&&age<WEATHER_TTL_MS?data.payload:null;
  } catch {return null;}
}
function terrainFromGrid(g:WeatherGrid|null):Terrain|null {
  if (!g||!g.points.every(p=>finite(p.elevation))) return null;
  const elev=g.points.map(p=>p.elevation as number),index=Math.floor(elev.length/2),center=elev[index];
  const r=reliefOf(center,elev.filter((_,i)=>i!==index));
  return {elevation:Math.round(center),relief:r.relief,reliefRange:r.range,sand:null,clay:null,soil:null,fetchedAt:g.fetchedAt};
}
export async function loadGrid(db:GridDb,lat:number,lng:number,size:number,bbox:Bbox,now:Date,
  options:{allowFetch:boolean;fetcher?:(cells:GridCell[],now:Date)=>Promise<WeatherGrid|null>;
    centerFetcher?:(lat:number,lng:number)=>Promise<WeatherSeries|null>}):Promise<GridResult> {
  const cells=gridCells(bbox,size),key=gridKey(lat,lng,size),today=kyivDate(now);
  const old=await cacheRead(db,key,now);
  let grid=validGrid(old,cells.length,today)?old:null;
  const cached=grid!==null;
  if (!grid&&options.allowFetch) {
    const fresh=await (options.fetcher??fetchGrid)(cells,now);
    if (validGrid(fresh,cells.length,today)) {
      grid=fresh;
      try {await db.from("weather_cache").upsert({cell_key:key,payload:grid,fetched_at:now.toISOString()},{onConflict:"cell_key"});} catch {/* forecast remains available */}
    }
  }
  // A failed grid must not prevent the ordinary forecast. Reuse the point cache first,
  // then fetch exactly one center series (standard bounded retries) for all forest runs.
  // Read-only map views never make either provider request.
  const point=weatherCell(lat,lng);
  const fallback=grid?null:await cacheRead(db,point.key,now);
  let center=grid?.points[Math.floor(cells.length/2)].series??(validSeries(fallback,today,false)?fallback:null);
  const centerCached=cached||(!grid&&center!==null);
  if (!center&&options.allowFetch) {
    try {
      const fresh=await (options.centerFetcher??fetchWeatherSeries)(point.lat,point.lng);
      if (validSeries(fresh,today,false)) {
        center=fresh;
        await db.from("weather_cache").upsert({cell_key:point.key,payload:center,fetched_at:now.toISOString()},{onConflict:"cell_key"});
      }
    } catch {/* unavailable weather remains explicit; a failed cache write does not erase fresh weather */}
  }
  return {grid,center:{series:center,cached:centerCached},terrain:terrainFromGrid(grid),cached};
}

export interface ForestCell { index:number; forest_type:string|null; stand_age_years:number|null; forest_km2:number }
const label=(v:number|null,unit:string)=>v===null?"Немає даних":`${round(v)} ${unit}`;
const color=(v:number|null,stops:number[],colors:string[])=>v===null?"#9CA3AF":colors[stops.filter(s=>v>=s).length];
export function shapeExtendedWeather(g:WeatherGrid,cells:GridCell[],forest:ForestCell[]) {
  const past=(p:GridPoint)=>p.series.precip.slice(0,30);
  const center=g.points[Math.floor(g.points.length/2)],s=center.series;
  const rain30=past(center).reduce((a,b)=>a+b,0);
  const temp=center.observedSoilT[30]?s.soilT[30]:null;
  const soil=s.soil[30]===null?null:s.soil[30]*100;
  const pressure=center.observedPressure[30]?pressureTrendFromDiff(s.pressureEnd[30]-s.pressureStart[30]):null;
  const trend=pressure===null?"Немає даних":pressure==="rising"?"Зростає":pressure==="falling"?"Падає":pressure==="smooth_decline_before_rain"?"Плавно знижується":"Стабільний";
  const daysAfter=computeDaysAfterRain(past(center));
  const make=(kind:"rain"|"soil"|"forest")=>({type:"FeatureCollection",features:cells.map(c=>{
    const p=g.points[c.index],f=forest.find(x=>x.index===c.index);
    const r=past(p).slice(-7).reduce((a,b)=>a+b,0);
    const m=p.series.soil[30]===null?null:p.series.soil[30]!*100;
    const fLabel=f&&f.forest_km2>0?forestTypeStyle(f.forest_type).label+(f.stand_age_years===null?" · Вік невідомий":` · ~${Math.round(f.stand_age_years)} р.`):"Немає даних про ліс";
    const props=kind==="rain"?{label:label(r,"мм"),color:color(r,[5,15,30],["#E0F2FE","#7DD3FC","#0284C7","#164E63"])}:
      kind==="soil"?{label:label(m,"% об."),color:color(m,[15,25,40],["#D6B48A","#B9D98B","#3D9970","#2563EB"])}:
      {label:fLabel,color:f&&f.forest_km2>0?forestTypeStyle(f.forest_type).color:"#9CA3AF",forest_type:f?.forest_type??null,stand_age_years:f?.stand_age_years??null};
    return {type:"Feature",geometry:{type:"Polygon",coordinates:[c.ring]},properties:{index:c.index,...props}};
  })});
  return {source_label:"Open-Meteo (open-meteo.com), оброблені модельні дані; сусідні клітинки можуть збігатися",forest_source_label:"Лісові дані карти; де даних немає, сітка сіра",as_of:g.fetchedAt,
    grid_size:Math.sqrt(cells.length),metrics:[
      {title:"Опади за 30 минулих днів",label:label(rain30,"мм")},
      {title:"Вологість ґрунту (0–7 см, сьогодні)",label:label(soil,"% об.")},
      {title:"Температура верхнього шару ґрунту (сьогодні)",label:label(temp,"°C")},
      {title:"GDD за 30 минулих днів (база 5 °C)",label:label(computeGDD(s.tmax.slice(0,30),s.tmin.slice(0,30)),"°C·д")},
      {title:"Тренд тиску сьогодні",label:trend},
      {title:"Днів після дощу ≥10 мм",label:daysAfter===999?"За 30 днів не було":String(daysAfter+1)},
    ],
    history:s.dates.slice(0,30).map((date,i)=>({date,temp_min:s.tmin[i],temp_max:s.tmax[i],rain:s.precip[i]})),
    layers:[
      {key:"rain",title:"Опади за 7 минулих днів",geojson:make("rain"),
        legend:[{label:"<5 мм",color:"#E0F2FE"},{label:"5–15 мм",color:"#7DD3FC"},{label:"15–30 мм",color:"#0284C7"},{label:"≥30 мм",color:"#164E63"}]},
      {key:"soil",title:"Вологість ґрунту",geojson:make("soil"),
        legend:[{label:"<15 %",color:"#D6B48A"},{label:"15–25 %",color:"#B9D98B"},{label:"25–40 %",color:"#3D9970"},{label:"≥40 %",color:"#2563EB"},{label:"Немає даних",color:"#9CA3AF"}]},
      {key:"forest",title:"Тип і вік лісу",geojson:make("forest"),
        legend:[...new Map(forest.filter(f=>f.forest_km2>0).map(f=>{const style=forestTypeStyle(f.forest_type);return [style.label,style] as const;})).values(),
          {label:"Немає даних",color:"#9CA3AF"}]},
    ],
  };
}
