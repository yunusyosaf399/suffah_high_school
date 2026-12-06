import {readFileSync} from 'node:fs';
import {test} from 'node:test';
import assert from 'node:assert/strict';
import {initializeTestEnvironment,assertFails} from '@firebase/rules-unit-testing';
import {collection,doc,writeBatch,query,where,orderBy,documentId,limit,startAfter,getDocsFromServer,getCountFromServer} from 'firebase/firestore';

test('outstanding pages cover old, partial and undated bills without returning paid records',async()=>{
 const env=await initializeTestEnvironment({projectId:'demo-suffah-inventory',firestore:{host:'127.0.0.1',port:8080,rules:readFileSync('../../firestore.rules','utf8')}});
 try{
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async ctx=>{
   const db=ctx.firestore(),batch=writeBatch(db);
   for(let i=0;i<137;i++){
    const paid=i%5===0,partial=!paid&&i%3===0;
    batch.set(doc(db,'finance_fee_bills','F'+String(i).padStart(3,'0')),{
      studentId:'S'+(i%9),amountMinor:10000,paidMinor:paid?10000:partial?2500:0,
      status:paid?'paid':partial?'partial':'unpaid',
      ...(i===136?{}:{month:i%2===0?'2022-01':'2026-12'})
    });
   }
   await batch.commit();
  });
  const owner=env.authenticatedContext('tQt6vca2zuagZipvknBwcmSRcrc2').firestore();
  const base=db=>query(collection(db,'finance_fee_bills'),where('status','in',['unpaid','partial']),orderBy(documentId()));
  const count=await getCountFromServer(base(owner));
  assert.equal(count.data().count,109);
  const seen=new Map(),sizes=[];
  let cursor;
  do{
   const page=await getDocsFromServer(cursor?query(base(owner),startAfter(cursor),limit(50)):query(base(owner),limit(50)));
   sizes.push(page.size);
   for(const row of page.docs){
    assert.ok(!seen.has(row.id));
    assert.ok(['unpaid','partial'].includes(row.data().status));
    seen.set(row.id,row.data());
   }
   if(page.size<50)break;
   cursor=page.docs.at(-1);
  }while(true);
  assert.deepEqual(sizes,[50,50,9]);
  assert.equal(seen.size,109);
  assert.equal(seen.get('F136').month,undefined);
  assert.ok([...seen.values()].some(d=>d.month==='2022-01'));
  assert.ok([...seen.values()].some(d=>d.status==='partial'));
  assert.ok(!seen.has('F000'));
  const stranger=env.authenticatedContext('unknown-account').firestore();
  await assertFails(getDocsFromServer(query(base(stranger),limit(50))));
  await assertFails(getCountFromServer(base(stranger)));
 }finally{await env.cleanup();}
});
