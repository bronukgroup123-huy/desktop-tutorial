import { assertEquals, assertRejects } from "jsr:@std/assert@1.0.19";
import { HttpError } from "../../functions/_shared/http.ts";
import { pointRegion, requestedRegion } from "../../functions/_shared/v1/region-access.ts";
import { mockDb } from "./mock-db.ts";
const user="11111111-1111-4111-8111-111111111111";
const url=(id?:string)=>new URL("https://example.test/v1-picks/map"+(id===undefined?"":"?region_id="+id));
function fixture(allowed: number[], geoRegion: number, extra: number|null=2) {
  return mockDb({
    "users.select":{data:{home_region_id:1,extra_region_id:extra},error:null},
    "rpc.get_accessible_region_ids":{data:allowed,error:null},
    "rpc.point_in_region":(c)=>({data:(c.args[0] as {region_id:number}).region_id===geoRegion,error:null}),
  });
}
Deno.test("region selection preserves default, permits only selected active region",async()=>{
  const db=fixture([1,2],2);
  assertEquals(await requestedRegion(db,user,url()),1);
  assertEquals(await requestedRegion(db,user,url("2")),2);
  assertEquals(await pointRegion(db,user,50,30),2);
  await assertRejects(()=>requestedRegion(db,user,url("3")),HttpError);
});
Deno.test("region selection retains stored data but denies inactive region",async()=>{
  const db=fixture([1],2);
  const a=await assertRejects(()=>requestedRegion(db,user,url("2")),HttpError);
  assertEquals(a.code,"pro_required");
  const b=await assertRejects(()=>pointRegion(db,user,50,30),HttpError);
  assertEquals(b.code,"pro_required");
});
Deno.test("default region is independent from Pro, third region denied",async()=>{
  const db=fixture([1],1);
  assertEquals(await pointRegion(db,user,50,30),1);
  assertEquals(await requestedRegion(db,user,url("1")),1);
  const err=await assertRejects(()=>pointRegion(fixture([1,2],3),user,50,30),HttpError);
  assertEquals(err.code,"outside_home_region");
});
