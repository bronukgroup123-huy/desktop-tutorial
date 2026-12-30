// Own closed hike archives. Database functions check the owner, entitlement and time.
import {assertMethod,HttpError,ok,type AuthUser} from "../http.ts";
import type {GuardianDb} from "./guardian.ts";

const UUID=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const ISO=/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d+)?(?:Z|[+-]\d{2}:\d{2})$/;
const MAX_POINTS=20000;
const NO_STORE={"Cache-Control":"no-store"};
interface ArchivePoint {lat:number;lng:number;recorded_at:string;low_accuracy:boolean}

function stableError(error:unknown):never {
  switch((error as {message?:string})?.message) {
    case "pro_required":throw new HttpError(403,"pro_required","Архів походів і GPX доступні в Pro.");
    case "validation_error":throw new HttpError(422,"validation_error","Невірна сторінка архіву.");
    case "archive_too_large":throw new HttpError(409,"archive_too_large","Цей трек занадто великий для одного GPX. Він не видалений; зверніться до підтримки.");
    default:throw new HttpError(503,"archive_unavailable","Не вдалося перевірити архів. Спробуйте пізніше.");
  }
}

/** GPX 1.1 (WGS84). Server values only; no user-written XML, names, or IDs. */
export function renderGpx(points:ArchivePoint[],closedAt:string) {
  const closed=new Date(closedAt);
  if (!Number.isFinite(closed.getTime())||points.length>MAX_POINTS) throw new Error("invalid archive");
  const ordered=[...points].sort((a,b)=>Date.parse(a.recorded_at)-Date.parse(b.recorded_at));
  const segments:string[]=[];
  let segment:string[]=[],previous:number|null=null,skip=0,count=0;
  const end=()=>{if(segment.length){segments.push("<trkseg>"+segment.join("")+"</trkseg>");segment=[];}previous=null;};
  for(const p of ordered) {
    const t=new Date(p.recorded_at);
    if(p.low_accuracy||!Number.isFinite(p.lat)||!Number.isFinite(p.lng)||p.lat<-90||p.lat>90||
      p.lng<-180||p.lng>180||!Number.isFinite(t.getTime())||t.getTime()>closed.getTime()+120000) {
      skip++;end();continue;
    }
    if(previous!==null&&t.getTime()-previous>10*60000)end();
    const lon=Number(p.lng.toFixed(6))===180?-180:p.lng;
    segment.push(`<trkpt lat="${p.lat.toFixed(6)}" lon="${lon.toFixed(6)}"><time>${t.toISOString()}</time></trkpt>`);
    previous=t.getTime();count++;
  }
  end();
  if(!count) return null;
  const date=closed.toISOString().slice(0,16).replace("T","-").replace(":","");
  return {filename:`mushroom-radar-${date}.gpx`,gpx:'<?xml version="1.0" encoding="UTF-8"?>\n'+
    '<gpx version="1.1" creator="Mushroom Radar" xmlns="http://www.topografix.com/GPX/1/1">'+
    '<trk><name>Грибний Радар</name>'+segments.join("")+'</trk></gpx>',
    point_count:count,omitted_points:skip};
}

export function isArchivePath(path:string):boolean {
  return /\/v1-guardian\/archive(?:\/[^/]+\/gpx)?\/?$/.test(path);
}

export async function handleArchive(req:Request,user:AuthUser,db:GuardianDb):Promise<Response> {
  assertMethod(req,["GET"]);
  if(user.isAnonymous) throw new HttpError(403,"pro_required","Архів походів і GPX доступні в Pro зареєстрованого акаунта.");
  const url=new URL(req.url);
  const exportPath=url.pathname.match(/\/v1-guardian\/archive\/([^/]+)\/gpx\/?$/);
  if(exportPath) {
    const id=exportPath[1];
    if(!UUID.test(id)) throw new HttpError(404,"hike_not_found","Похід не знайдено.");
    const r=await db.rpc("get_hike_gpx_track",{p_user_id:user.id,p_hike_id:id.toLowerCase()});
    if(r.error)stableError(r.error);
    const data=r.data as {closed_at:string;points:ArchivePoint[]}|null;
    if(!data)throw new HttpError(404,"hike_not_found","Похід не знайдено або архів уже недоступний.");
    const file=renderGpx(data.points,data.closed_at);
    if(!file)throw new HttpError(409,"hike_track_unavailable","У цього походу немає збережених точних GPS-точок.");
    return ok(file,req,200,NO_STORE);
  }
  const before=url.searchParams.get("before"),id=url.searchParams.get("before_id");
  if((before===null)!==(id===null)||before!==null&&(!ISO.test(before)||!Number.isFinite(Date.parse(before)))||
    id!==null&&!UUID.test(id))throw new HttpError(422,"validation_error","Невірна сторінка архіву.");
  const r=await db.rpc("list_hike_archives",{p_user_id:user.id,p_before:before,p_before_id:id});
  if(r.error)stableError(r.error);
  if(!r.data)throw new HttpError(503,"archive_unavailable","Архів тимчасово недоступний.");
  return ok(r.data,req,200,NO_STORE);
}
