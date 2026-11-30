import {test} from 'node:test';
import assert from 'node:assert/strict';
import {cycleDate,schoolDate,normalizedSettings,deadlineDue,unpaid,collect,permitted,budgetedFetch} from '../src/index.js';
test('Pakistan day and configurable daily start',()=>{
 assert.equal(schoolDate(Date.parse('2026-11-30T20:00:00Z')),'2026-12-01');
 assert.equal(cycleDate(Date.parse('2026-12-01T01:29:00Z'),390),'2026-11-30');
 assert.equal(cycleDate(Date.parse('2026-12-01T01:30:00Z'),390),'2026-12-01');
});
test('disabled by default, permissions and completion checked',()=>{
 assert.equal(normalizedSettings().enabled,false);
 assert.equal(permitted({active:true,permissions:{parent_fees:false}},'parent_fees'),false);
 assert.equal(unpaid({amountMinor:100,paidMinor:100}),false);
 assert.equal(deadlineDue({id:'x',due:'2026-12-05'},{partial:{x:100}},'2026-12-01',7),false);
 assert.equal(deadlineDue({id:'x',due:'2026-12-05'},{},'2026-12-01',7),true);
});
test('parent only uses admitted linked students and stable fee identity',async()=>{
 const db={batchGet:async()=>new Map([['students/a',{classId:'c',status:'admitted'}],['students/b',{classId:'c',status:'withdrawn'}]]),query:async(c,o)=>{
  assert.equal(c,'finance_fee_bills');assert.equal(o.filters[0].fieldFilter.value.stringValue,'a');
  return [{id:'x',data:{category:'tuition',month:'2026-12',amountMinor:500,paidMinor:0}}];
 }};
 const u={id:'p',data:{role:'parent',active:true,linkedStudentIds:['a','b']}};
 const settings=normalizedSettings({enabled:true,categories:{feeDue:true},feeDay:5});
 const a=await collect(db,u,'owner',settings,'2026-12-05'),b=await collect(db,u,'owner',settings,'2026-12-06');
 assert.equal(a.length,1);assert.deepEqual(a,b);
 assert.deepEqual(await collect(db,{...u,data:{...u.data,permissions:{parent_fees:false}}},'owner',settings,'2026-12-05'),[]);
});
test('request budget refuses additional subrequests',async()=>{
 const b=budgetedFetch(async()=>new Response('ok'));
 for(let i=0;i<43;i++)await b.request('https://example.com');
 await assert.rejects(b.request('https://example.com'),/budget/);
});
