import 'jsr:@supabase/functions-js/edge-runtime.d.ts'
const reply=(data:unknown,status=200)=>new Response(JSON.stringify(data),{status,headers:{"Content-Type":"application/json","Cache-Control":"no-store"}});
Deno.serve(async req=>{
 if(req.method!=="POST")return reply({error:"method"},405);
 const secret=Deno.env.get("AIHUB_INDEX_JOB_SECRET");
 if(!secret||secret.length<32||req.headers.get("x-aihub-job-secret")!==secret)return reply({error:"unauthorized"},401);
 const url=Deno.env.get("SUPABASE_URL"),key=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
 if(!url||!key)return reply({error:"configuration"},503);
 const headers={apikey:key,Authorization:"Bearer "+key,"Content-Type":"application/json"};
 const rpc=async(name:string,body:unknown)=>{const r=await fetch(url+"/rest/v1/rpc/"+name,{method:"POST",headers,body:JSON.stringify(body)});if(!r.ok)throw Error("rpc");return r.json()};
 try{
 const rows=await rpc("aihub_job_pending",{});let indexed=0,failed=0;
 if(!Array.isArray(rows))throw Error("invalid batch");
 if(rows.length){const session=new Supabase.ai.Session("gte-small");
 for(const row of rows){try{const vector=Array.from(await session.run([row.title,row.category,row.content].join(" ").slice(0,2000),{mean_pool:true,normalize:true}) as ArrayLike<number>);if(vector.length!==384||vector.some(x=>!Number.isFinite(x)))throw Error("vector");const saved=await rpc("aihub_job_store",{p_id:row.id,p_fingerprint:row.fingerprint,p_embedding:vector});if(saved===true)indexed++;else failed++;}catch{failed++;}}}
 await rpc("aihub_job_log",{p_indexed:indexed,p_failed:failed});
 return reply({indexed,failed});
 }catch{return reply({error:"index job failed"},500)}
});
