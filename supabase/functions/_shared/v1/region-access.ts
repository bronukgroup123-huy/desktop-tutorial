// Shared server-side selection of regions. The client may request an ID, never grant one.
import { HttpError, requireHomeRegion, type UsersReadDb } from "../http.ts";

export interface RegionAccessDb extends UsersReadDb {
  rpc(fn: string, params: Record<string, unknown>): PromiseLike<{data: unknown;error: unknown}>;
}
export async function loadRegionSelection(db: UsersReadDb, userId: string) {
  const {data,error} = await db.from("users").select("home_region_id, extra_region_id").eq("id",userId).maybeSingle();
  if (error) throw new HttpError(500,"db_error","Не вдалося перевірити область");
  if (!data) throw new HttpError(404,"me_not_found","Профіль не знайдено");
  return { home: requireHomeRegion(data.home_region_id ?? null), extra: (data.extra_region_id ?? null) as number|null };
}
async function permitsExtra(db: RegionAccessDb,userId: string,id: number): Promise<boolean> {
  const {data,error}=await db.rpc("get_accessible_region_ids",{p_user_id:userId});
  if (error) throw new HttpError(500,"db_error","Не вдалося перевірити доступ до області");
  return Array.isArray(data)&&data.includes(id);
}
function outside(): never {
  throw new HttpError(403,"outside_home_region","Точка поза доступними вам областями");
}
function proRequired(): never {
  throw new HttpError(403,"pro_required","Додаткова область доступна лише з чинним Pro");
}
/** Omitted query parameter preserves the old API behavior. */
export async function requestedRegion(db: RegionAccessDb,userId: string,url: URL): Promise<number> {
  const {home,extra}=await loadRegionSelection(db,userId);
  const raw=url.searchParams.get("region_id");
  if (raw===null) return home;
  if (!/^[1-9][0-9]{0,9}$/.test(raw)||Number(raw)>2147483647) {
    throw new HttpError(400,"invalid_region_id","Некоректний номер області");
  }
  const id=Number(raw);
  if (id===home) return home;
  if (id!==extra) return outside();
  if (!await permitsExtra(db,userId,id)) return proRequired();
  return id;
}
/** Point actions use the actual location, not an arbitrary region supplied by the APK. */
export async function pointRegion(db: RegionAccessDb,userId: string,lat: number,lng: number): Promise<number> {
  const {home,extra}=await loadRegionSelection(db,userId);
  const primary=await db.rpc("point_in_region",{lat,lng,region_id:home});
  if (primary.error) throw new HttpError(500,"db_error","Не вдалося перевірити область");
  if (primary.data===true) return home;
  if (extra!==null) {
    const second=await db.rpc("point_in_region",{lat,lng,region_id:extra});
    if (second.error) throw new HttpError(500,"db_error","Не вдалося перевірити область");
    if (second.data===true) {
      if (!await permitsExtra(db,userId,extra)) return proRequired();
      return extra;
    }
  }
  return outside();
}
