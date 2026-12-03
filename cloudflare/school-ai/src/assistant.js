import {assistantAppGuide} from './assistant-guide.js';
// Read-only assistant gateway. Never accepts arbitrary provider URLs or keys.
const roles=new Set(['owner','principal','teacher','parent','examiner','canteen_seller','inventory_manager']);
const reply=(status,body)=>Response.json(body,{status,headers:{'Cache-Control':'no-store','X-Content-Type-Options':'nosniff'}});
export function allowedProfile(profile,uid,ownerUid){
 const role=profile?.role?.stringValue;
 return profile?.active?.booleanValue===true&&profile?.removed?.booleanValue!==true&&roles.has(role)&&
 (role==='owner'?uid===ownerUid&&profile?.permissions?.mapValue?.fields?.ai_assistant?.booleanValue!==false:profile?.permissions?.mapValue?.fields?.ai_assistant?.booleanValue===true);
}
export function validateAssistantInput(body){
 if(!body||typeof body.question!=='string'||!body.question.trim()||body.question.length>2000||
 Object.keys(body).some(k=>k!=='question'&&k!=='history'))return null;
 if(!validHistory(body.history,body.question.length))return null;
 return body.question.trim();
}
export function validHistory(history,questionLength=0){
 if(history===undefined)return true;
 if(!Array.isArray(history)||history.length>11)return false;
 let chars=questionLength;
 for(const turn of history){
 if(!turn||typeof turn!=='object'||Object.keys(turn).some(k=>k!=='role'&&k!=='text')||!['user','assistant'].includes(turn.role)||typeof turn.text!=='string'||!turn.text.trim()||turn.text.length>4000)return false;
 chars+=turn.text.length;
 }
 return chars<=10000;
}
export async function assistant(request,env,{uidFromBearer,getDoc}){
 try{
 const bearer=request.headers.get('Authorization')||'';
 const uid=uidFromBearer(bearer);
 if(!(await env.AI_LIMIT.limit({key:request.headers.get('CF-Connecting-IP')||'unknown'})).success)return reply(429,{error:'Request limit reached.'});
 const profile=await getDoc(env,bearer,['users',uid]);
 if(!allowedProfile(profile,uid,env.SCHOOL_OWNER_UID))return reply(403,{error:'Assistant access must be enabled by the owner.'});
 if(!(await env.USER_LIMIT.limit({key:uid})).success)return reply(429,{error:'AI request limit reached.'});
 if(request.headers.get('content-type')?.split(';')[0]!=='application/json')return reply(415,{error:'JSON required.'});
 const reader=request.body?.getReader();if(!reader)return reply(400,{error:'Missing body.'});
 let size=0;const chunks=[];while(true){const {done,value}=await reader.read();if(done)break;size+=value.length;if(size>48000){await reader.cancel();return reply(413,{error:'Request too large.'});}chunks.push(value);}
 const bytes=new Uint8Array(size);let offset=0;for(const chunk of chunks){bytes.set(chunk,offset);offset+=chunk.length;}
 let body;try{body=JSON.parse(new TextDecoder().decode(bytes));}catch{return reply(400,{error:'Invalid JSON.'});}
 const question=validateAssistantInput(body);if(!question)return reply(400,{error:'Invalid question.'});
 const key=env.GEMINI_API_KEY,model=env.GEMINI_MODEL;
 if(!key||!/^gemini-[a-z0-9.-]+$/.test(model||''))return reply(503,{error:'AI provider unavailable.'});
 const result=await fetch('https://generativelanguage.googleapis.com/v1beta/models/'+model+':generateContent',{method:'POST',redirect:'error',signal:AbortSignal.timeout(30000),headers:{'Content-Type':'application/json','x-goog-api-key':key},body:JSON.stringify({systemInstruction:{parts:[{text:assistantAppGuide+'\nAuthenticated role: '+profile.role.stringValue+'. Explicitly disabled permissions: '+Object.entries(profile.permissions?.mapValue?.fields||{}).filter(([,v])=>v.booleanValue===false).map(([k])=>k).join(', ')}]},contents:[...(body.history||[]).map(t=>({role:t.role==='assistant'?'model':'user',parts:[{text:t.text}]})),{role:'user',parts:[{text:question}]}],generationConfig:{maxOutputTokens:4096,temperature:0.2}})});
 if(!result.ok)return reply(result.status===429?429:502,{error:'AI provider request failed.'});
 const data=await result.json();const answer=(data.candidates?.[0]?.content?.parts||[]).filter(p=>p.thought!==true&&typeof p.text==='string').map(p=>p.text).join('');
 if(!answer)return reply(502,{error:'No answer returned.'});
 return reply(200,{answer,provider:'gemini',model});
 }catch(e){return reply([401,403,503].includes(e.status)?e.status:502,{error:'Assistant request could not be completed.'});}
}
