import test from 'node:test';
import assert from 'node:assert/strict';
import {createFirestoreRestDatabase} from '../src/index.js';

const json=(data,status=200)=>Response.json(data,{status});
function fixture(commit){
  let begins=0,commits=0,rollbacks=0;
  const db=createFirestoreRestDatabase({auth:'test',prefix:'projects/demo-test/databases/(default)/documents/',base:'http://127.0.0.1:8080/v1/test',transport:async url=>{
    if(url.endsWith(':beginTransaction'))return json({transaction:'tx'+(++begins)});
    if(url.endsWith(':rollback')){rollbacks++;return json({});}
    if(url.endsWith(':commit'))return commit(++commits);
    throw Error('Unexpected request');
  }});
  return {db,stats:()=>({begins,commits,rollbacks})};
}
test('explicit Firestore ABORTED retries entire transaction and returns committed version',async()=>{
  const f=fixture(n=>n===1?json({error:{status:'ABORTED'}},409):json({writeResults:[{transformResults:[{timestampValue:'2026-12-06T10:00:00.123456Z'}]}]}));
  const attempts=[];
  const result=await f.db.transaction(async tx=>{
    attempts.push(tx);return {writes:[{}],result:{id:'saved'},returnTimestampAt:0};
  },{retryAborted:true});
  assert.deepEqual(attempts,['tx1','tx2']);
  assert.deepEqual(result,{id:'saved',updatedAt:'2026-12-06T10:00:00.123456Z'});
  assert.deepEqual(f.stats(),{begins:2,commits:2,rollbacks:1});
});
test('unknown commit outcome is never automatically replayed',async()=>{
  const f=fixture(()=>{throw Error('Network disconnected after send');});
  await assert.rejects(f.db.transaction(async()=>({writes:[{}],result:{}}),{retryAborted:true}),/Network disconnected/);
  assert.deepEqual(f.stats(),{begins:1,commits:1,rollbacks:1});
});
test('explicit abort retries are capped and disabled by default',async()=>{
  const f=fixture(()=>json({error:{status:'ABORTED'}},409));
  await assert.rejects(f.db.transaction(async()=>({writes:[{}],result:{}}),{retryAborted:true}),/Concurrent/);
  assert.equal(f.stats().commits,3);
  const g=fixture(()=>json({error:{status:'ABORTED'}},409));
  await assert.rejects(g.db.transaction(async()=>({writes:[{}],result:{}})),/Concurrent/);
  assert.equal(g.stats().commits,1);
});
test('business conflicts and ordinary failed preconditions are not retried',async()=>{
  const f=fixture(()=>json({error:{status:'FAILED_PRECONDITION'}},412));
  await assert.rejects(f.db.transaction(async()=>({writes:[{}],result:{}}),{retryAborted:true}));
  assert.equal(f.stats().commits,1);
  const g=fixture(()=>{throw Error('Must not commit');});
  await assert.rejects(g.db.transaction(async()=>{throw Error('Stale record');},{retryAborted:true}),/Stale record/);
  assert.equal(g.stats().commits,0);
  assert.equal(g.stats().begins,1);
});
