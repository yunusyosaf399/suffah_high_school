import {assistant} from './assistant.js';
function fail(status,message){const e=new Error(message);e.status=status;throw e;}
const validId=v=>typeof v==='string'&&v.length>=1&&v.length<=200&&!/[/\x00-\x1f]/.test(v)&&v!=='.'&&v!=='..';
function uidFromBearer(bearer){
 if(!/^Bearer [A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/.test(bearer)||bearer.length>12000)fail(401,'Sign in again.');
 try{const p=bearer.split('.')[1];const uid=JSON.parse(atob(p.replace(/-/g,'+').replace(/_/g,'/'))).sub;if(!validId(uid))throw Error();return uid;}
 catch{fail(401,'Sign in again.');}
}
async function getDoc(env,bearer,parts){
 const url='https://firestore.googleapis.com/v1/projects/'+encodeURIComponent(env.FIREBASE_PROJECT_ID)+'/databases/(default)/documents/'+parts.map(encodeURIComponent).join('/');
 const r=await fetch(url,{headers:{Authorization:bearer},redirect:'manual'});
 if(r.status===401)fail(401,'Sign in again.');
 if(r.status===403)fail(403,'Academic management permission required.');
 if(r.status===404)return null;
 if(!r.ok)fail(503,'Academic records are temporarily unavailable.');
 return (await r.json()).fields||{};
}

export default {
 async fetch(request,env){
 const path=new URL(request.url).pathname;
 if(path==='/health'&&request.method==='GET')return Response.json({service:'suffah-school-ai-assistant',ready:Boolean(env.GEMINI_API_KEY&&env.GEMINI_MODEL)},{headers:{'Cache-Control':'no-store'}});
 if(path==='/v1/assistant/chat'&&request.method==='POST')return assistant(request,env,{uidFromBearer,getDoc});
 return new Response('Not found',{status:404});
 }
};
