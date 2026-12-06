'use strict';
const {test}=require('node:test');
const assert=require('node:assert/strict');
const {SHARDS,MAX_EVENTS,project,bucket,planDirectory,publishDirectory}=require('../school_change_feed');

const first=[{id:'a',fullName:'Alice',active:true},{id:'b',fullName:'Bob',active:true}];
const bootstrap=()=>planDirectory('students',null,[],first,()=> 'g1');

test('initial publication is disabled, bounded and private',()=>{
 const result=bootstrap();
 assert.equal(result.head.enabled,false);
 assert.equal(result.head.rowCount,2);
 assert.equal(result.head.floor,result.head.revision);
 assert.equal(result.shards.length,SHARDS);
 assert.equal(result.events.length,0);
 assert.deepEqual(project('students','a',{fullName:'Alice',guardianPhone:'secret',details:{address:'secret'},active:true}),first[0]);
 assert.equal(result.shards[bucket('a')].rows.find(r=>r.id==='a').fullName,'Alice');
});
test('changes produce contiguous revisions, explicit deletes and safe projections',()=>{
 const start=bootstrap();
 const next=[{id:'a',fullName:'Alicia',active:true},{id:'c',fullName:'Charlie',active:true}];
 const result=planDirectory('students',start.head,first,next);
 assert.equal(result.head.generation,'g1');
 assert.equal(result.head.revision,start.head.revision+3);
 assert.deepEqual(result.events.map(e=>e.revision),[2,3,4]);
 assert.deepEqual(result.events[0],{recordId:'b',operation:'delete',generation:'g1',revision:2});
 assert.deepEqual(result.events[1].row,{fullName:'Alicia',active:true});
 assert.equal(result.head.rowCount,2);
});
test('unchanged records produce no writes',()=>{
 const result=planDirectory('students',bootstrap().head,first,[...first].reverse());
 assert.equal(result.changed,false);
 assert.equal(result.shards.length,0);
 assert.equal(result.events.length,0);
});
test('large batch rotates generation instead of publishing a partial journal',()=>{
 const next=Array.from({length:MAX_EVENTS+1},(_,i)=>({id:'new'+i,fullName:'Example'}));
 const result=planDirectory('students',bootstrap().head,first,next,()=> 'g2');
 assert.equal(result.reset,true);
 assert.equal(result.head.generation,'g2');
 assert.equal(result.head.floor,result.head.revision);
 assert.equal(result.events.length,0);
 assert.equal(result.shards.length,SHARDS);
});
test('invalid sources and incompatible active feeds fail closed',()=>{
 assert.throws(()=>planDirectory('students',{...bootstrap().head,enabled:true},first,first),/active feed/);
 assert.throws(()=>planDirectory('students',bootstrap().head,first.slice(1),first),/Incomplete/);
 assert.throws(()=>planDirectory('students',null,[],[first[0],first[0]]),/Invalid/);
 assert.throws(()=>planDirectory('students',null,[],[{...first[0],guardianPhone:'private'}]),/Invalid/);
 assert.throws(()=>project('classes','bad/path',{}),/Invalid/);
 assert.throws(()=>project('staff','x',{fullName:'x'.repeat(9000)}),/size/);
});

function fakeDb(rows,previous=null,shards=null) {
 const writes=[];
 const doc=(path)=>({path,collection:c=>collection(path+'/'+c)});
 const collection=(path)=>({path,doc:id=>doc(path+'/'+id),limit:n=>({path,n})});
 const db={collection,runTransaction:async fn=>fn({
  get:async ref=>ref.path==='students'
   ?{docs:rows.map(({id,...data})=>({id,data:()=>data}))}
   :{exists:!!previous,data:()=>previous},
  getAll:async(...refs)=>refs.map((_,i)=>({exists:!!shards,data:()=>shards?.[i]})),
  set:(ref,data)=>writes.push({type:'set',path:ref.path,data}),
  create:(ref,data)=>writes.push({type:'create',path:ref.path,data}),
 })};
 return {db,writes};
}
test('preview never writes; publication commits only feed documents',async()=>{
 const {db,writes}=fakeDb(first);
 const preview=await publishDirectory(db,'students');
 assert.equal(preview.published,false);
 assert.equal(writes.length,0);
 const result=await publishDirectory(db,'students',{publish:true});
 assert.equal(result.published,true);
 assert.equal(writes.length,SHARDS+1);
 assert.ok(writes.every(w=>w.path.startsWith('school_sync_feeds/students')));
 assert.equal(writes.at(-1).data.enabled,false);
});
test('oversized source and missing shards never stage any writes',async()=>{
 const oversized=fakeDb(Array.from({length:1001},(_,i)=>({id:String(i)})));
 await assert.rejects(publishDirectory(oversized.db,'students',{publish:true}),/row limit/);
 assert.equal(oversized.writes.length,0);
 const missing=fakeDb(first,bootstrap().head);
 await assert.rejects(publishDirectory(missing.db,'students',{publish:true}),/Missing/);
 assert.equal(missing.writes.length,0);
});
