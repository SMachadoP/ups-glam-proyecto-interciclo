import http from 'k6/http';
import { sleep, check } from 'k6';
import { Trend, Counter, Rate } from 'k6/metrics';
import crypto from 'k6/crypto';
import exec from 'k6/execution';
const config=JSON.parse(open(__ENV.USERS_FILE || '../users.json'));
const reference=JSON.parse(open('./reference.json'));
const image=open('../data/rgb_1024.png','b');
const api=(__ENV.API_URL || config.api_url).replace(/\/$/,'');
const hold=Number(__ENV.HOLD_SECONDS || 45),drain=Number(__ENV.DRAIN_SECONDS || 300),maxVus=Number(__ENV.MAX_VUS || 16);
if(maxVus<8)throw new Error('MAX_VUS debe ser al menos 8.');
// Tres mesetas de carga, estrés hasta un máximo predefinido, drenaje y recuperación.
export const options={
 setupTimeout: '180s',
 scenarios:{platform:{executor:'ramping-vus',startVUs:0,gracefulRampDown:'300s',stages:[
  {duration:'5s',target:1},{duration:'10s',target:1}, // calentamiento
  {duration:`${hold}s`,target:1},{duration:'2s',target:2},{duration:`${hold}s`,target:2},
  {duration:'2s',target:4},{duration:`${hold}s`,target:4},
  {duration:'5s',target:8},{duration:`${hold}s`,target:8},
  {duration:'5s',target:maxVus},{duration:`${hold}s`,target:maxVus},
  {duration:'1s',target:0},{duration:`${drain}s`,target:0},
  {duration:'2s',target:1},{duration:`${hold}s`,target:1},{duration:'1s',target:0},
 ]}},
 summaryTrendStats:['count','med','p(95)','min','max'],
 thresholds:{'correct_result':['rate==1'],'completed_images':['count>0'],'completed_images{phase:recovery}':['count>0'],
  'processing_ms{phase:load_1}':['p(95)<300000'],
  'processing_ms{phase:load_2}':['p(95)<300000'],
  'processing_ms{phase:load_4}':['p(95)<300000'],
  'processing_ms{phase:stress}':['p(95)<300000'],
  'processing_ms{phase:recovery}':['p(95)<300000']},
};
const duration=new Trend('processing_ms',true),completed=new Counter('completed_images');
const failed=new Counter('failed_images'),rejected=new Counter('rejected_images'),incomplete=new Counter('incomplete_images');
const correct=new Rate('correct_result'),started=new Counter('started_images');
function add(metric,value,tag){if(tag.phase!=='warmup')metric.add(value,tag);}
function phase(){
 const t=(Date.now()-exec.scenario.startTime)/1000;
 if(t<15)return 'warmup';if(t<15+hold)return 'load_1';if(t<17+2*hold)return 'load_2';if(t<19+3*hold)return 'load_4';
 if(t<30+5*hold)return 'stress';return 'recovery';
}
export function setup(){
 if(config.users.length<maxVus)throw new Error(`Configura al menos ${maxVus} cuentas de prueba, una por usuario virtual.`);
 const users=config.users.slice(0,maxVus).map(u=>{
  const r=http.post(config.supabase_url+'/auth/v1/token?grant_type=password',JSON.stringify(u),{headers:{apikey:config.publishable_key,'Content-Type':'application/json'}});
  if(r.status!==200)throw new Error('No se pudo autenticar una cuenta de prueba.');const b=r.json();return {token:b.access_token,uid:b.user.id};
 });
 if(new Set(users.map(u=>u.uid)).size!==maxVus)throw new Error('Las cuentas deben ser distintas.');
 return users;
}
export default function(users){
 const u=users[__VU-1],tag={phase:phase()},start=Date.now();let id=null;
 add(started,1,tag);
 const headers={Authorization:'Bearer '+u.token};
 try{
  const accepted=http.post(api+'/api/process',{image:http.file(image,'rgb.png','image/png'),filter:'media',parameters:'{"mask":9}',threads:'256'},{headers,tags:tag,timeout:'45s'});
  if(accepted.status===429){add(rejected,1,tag);return;}
  if(accepted.status!==202){add(failed,1,tag);return;}
  id=accepted.json('request_id');const deadline=Date.now()+300000;
  while(Date.now()<deadline){
   const r=http.get(api+'/api/jobs/'+id,{headers,tags:tag,timeout:'30s'});
   if(r.status!==200){add(failed,1,tag);return;}const j=r.json();
   if(j.status==='rejected'){add(rejected,1,tag);return;}
   if(j.status==='failed'){add(failed,1,tag);return;}
   if(j.status==='completed'){
    const png=http.get(j.result_url,{responseType:'binary',tags:tag,timeout:'60s'});
    const m=j.metrics,valid=png.status===200 && j.request_id===id && j.user_id===u.uid && m.user_id===u.uid &&
     m.request_id===id && m.details.request_id===id && m.width===reference.width && m.height===reference.height && j.filter_id===reference.filter && j.parameters.mask===9 && j.threads===256 &&
     m.total_threads===m.details.launches.reduce((sum,x)=>sum+x.block.reduce((a,b)=>a*b,1)*x.grid.reduce((a,b)=>a*b,1),0) &&
     m.details.backend==='pycuda_real' && crypto.sha256(png.body,'hex')===reference.sha256;
    add(correct,valid,tag);check(valid,{'resultado corresponde a solicitud y usuario':x=>x},tag);
    if(!valid){add(failed,1,tag);return;}
    const ms=Date.now()-start;add(completed,1,tag);add(duration,ms,tag);
    console.log(JSON.stringify({phase:tag.phase,request_id:id,user_id:u.uid,status:'completed',client_ms:ms,kernel_ms:m.kernel_ms,total_threads:m.total_threads}));return;
   }
   sleep(.5);
  }
  add(incomplete,1,tag);
 }catch(e){add(failed,1,tag);console.log(JSON.stringify({phase:tag.phase,request_id:id,status:'client_error'}));}
 finally{sleep(.2);}
}
