import {assert,assertEquals} from "jsr:@std/assert@1.0.19";
import {renderGpx} from "../../functions/_shared/v1/guardian-archive.ts";
import {handleGuardian} from "../../functions/_shared/v1/guardian.ts";
import {handle} from "../../functions/_shared/http.ts";
import {mockDb,req,RL_OK,verifyAs,type Results} from "./mock-db.ts";

const USER="11111111-1111-4111-8111-111111111111";
const ID="aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa";
const URL="http://localhost/v1-guardian/archive";
const when="2026-12-28T10:00:00Z";
const pts=[
 {lat:50.4,lng:28.6,recorded_at:"2026-12-28T09:00:00Z",low_accuracy:false},
 {lat:50.41,lng:28.61,recorded_at:"2026-12-28T09:01:00Z",low_accuracy:true},
 {lat:50.42,lng:28.62,recorded_at:"2026-12-28T09:02:00Z",low_accuracy:false},
 {lat:50.43,lng:180,recorded_at:"2026-12-28T09:40:00Z",low_accuracy:false},
];
const db=(r:Results={})=>mockDb({...RL_OK,...r});
const run=(d:ReturnType<typeof mockDb>,request:Request,guest=false)=>handle(r=>handleGuardian(r,{db:d,verify:verifyAs(USER,guest)}))(request);

Deno.test("GPX 1.1 contains only ordered accurate fixes, breaks segments on gaps",()=>{
 const g=renderGpx([...pts].reverse(),when)!;
 assertEquals(g.filename,"mushroom-radar-2026-12-28-1000.gpx");
 assertEquals(g.point_count,3);assertEquals(g.omitted_points,1);
 assert(g.gpx.includes('xmlns="http://www.topografix.com/GPX/1/1"'));
 assertEquals(g.gpx.match(/<trkseg>/g)?.length,3);
 assert(g.gpx.indexOf("50.400000")<g.gpx.indexOf("50.420000"));
 assert(!g.gpx.includes("50.410000"));
 assert(g.gpx.includes('lon="-180.000000"'));
 assertEquals(renderGpx([pts[1]],when),null);
});
Deno.test("archive routes reject guest, Free and malformed pagination before data",async()=>{
 const denied=db({"rpc.list_hike_archives":{data:null,error:{message:"pro_required"}}});
 assertEquals((await run(denied,req("GET",URL),true)).status,403);
 assertEquals(denied.calls.filter(c=>c.key==="rpc.list_hike_archives").length,0);
 assertEquals((await run(denied,req("GET",URL))).status,403);
 assertEquals((await run(denied,req("GET",URL+"?before=invalid"))).status,422);
});
Deno.test("archive metadata and GPX bind only verified user and no-store",async()=>{
 const d=db({
   "rpc.list_hike_archives":{data:{items:[{id:ID}],next_cursor:null},error:null},
   "rpc.get_hike_gpx_track":{data:{closed_at:when,points:pts},error:null},
 });
 const list=await run(d,req("GET",URL+"?user_id=foreign"));
 assertEquals(list.status,200);assertEquals(list.headers.get("Cache-Control"),"no-store");
 assertEquals(d.calls.find(c=>c.key==="rpc.list_hike_archives")?.args[0],{p_user_id:USER,p_before:null,p_before_id:null});
 const gpx=await run(d,req("GET",URL+"/"+ID+"/gpx?user_id=foreign"));
 assertEquals(gpx.status,200);assertEquals(gpx.headers.get("Cache-Control"),"no-store");
 assertEquals(d.calls.find(c=>c.key==="rpc.get_hike_gpx_track")?.args[0],{p_user_id:USER,p_hike_id:ID});
 assertEquals((await gpx.json()).data.point_count,3);
});
Deno.test("foreign/expired/overlarge archive cannot return partial data",async()=>{
 const path=URL+"/"+ID+"/gpx";
 for(const [data,error,status] of [[null,null,404],[null,{message:"pro_required"},403],[null,{message:"archive_too_large"},409],[{closed_at:when,points:[]},null,409]] as const){
   assertEquals((await run(db({"rpc.get_hike_gpx_track":{data,error}}),req("GET",path))).status,status);
 }
});
Deno.test("legacy owner detail never exposes closed live recovery rows",async()=>{
 const d=db({
   "users.select":c=>({data:c.filters.some(f=>f[0]==="id"&&Array.isArray(f[1]))?
      [{id:USER,handle:"Лісовик",name:"Лісовик",avatar:null}]:{id:USER,handle:"Лісовик",name:"Лісовик",avatar:null},error:null}),
   "hikes.select":{data:{id:ID,owner_id:USER,status:"closed",route:[{lat:50.4,lng:28.6,label:"Старт"}],
     started_at:"2026-12-28T09:00:00Z",expected_return:when,closed_at:when,last_lat:null,last_lng:null,
     last_at:null,last_signal_at:null,last_accuracy:null,battery:null,gps_issue_at:null,check_sent_at:null,
     alert_sent_at:null,sos_at:null,sos_revision:0},error:null},
   "hike_guardians.select":{data:[],error:null},
   "hike_points.select":{data:pts,error:null},
 });
 const r=await run(d,req("GET","http://localhost/v1-guardian?hike="+ID));
 assertEquals(r.status,200);
 assertEquals((await r.json()).data.hike.track,[]);
 assertEquals(d.calls.some(c=>c.key==="hike_points.select"),false);
});
Deno.test("live Guardian request loses access if the hike closes while reading",async()=>{
 const owner="22222222-2222-4222-8222-222222222222";
 const hike={id:ID,owner_id:owner,status:"active",route:[{lat:50.4,lng:28.6,label:"Старт"}],
   started_at:"2026-12-28T09:00:00Z",expected_return:when,closed_at:null,last_lat:50.4,last_lng:28.6,
   last_at:when,last_signal_at:when,last_accuracy:10,battery:90,gps_issue_at:null,check_sent_at:null,
   alert_sent_at:null,sos_at:null,sos_revision:0};
 let reads=0;
 const d=db({
   "users.select":{data:{id:USER,handle:"Лісовик",name:"Лісовик",avatar:null},error:null},
   "hikes.select":()=>({data:++reads===1?hike:{...hike,status:"closed",closed_at:when,last_lat:null,last_lng:null},error:null}),
   "hike_guardians.select":{data:[{guardian_id:USER}],error:null},
   "hike_points.select":{data:pts,error:null},
 });
 assertEquals((await run(d,req("GET","http://localhost/v1-guardian?hike="+ID))).status,404);
});
