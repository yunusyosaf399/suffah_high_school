import test from 'node:test';
import assert from 'node:assert/strict';
import {financeCorrectionAction} from '../src/finance-corrections.js';
import {OWNER} from '../src/policy.js';
function fixture(){
 const docs=new Map();let version=0;
 const set=(path,data)=>docs.set(path,{path,data:structuredClone(data),version:'v'+(++version)});
 set('users/'+OWNER,{role:'owner',active:true});
 set('users/principal',{role:'principal',active:true});
 set('users/teacher',{role:'teacher',active:true});
 set('students/s1',{active:true,status:'admitted'});
 const db={
  get:async p=>docs.has(p)?structuredClone(docs.get(p)):null,
  queryAll:async(c,k,v)=>[...docs.values()].filter(r=>r.path.startsWith(c+'/')&&r.data[k]===v).map(r=>structuredClone(r)),
  batchGet:async paths=>new Map(paths.filter(p=>docs.has(p)).map(p=>[p,structuredClone(docs.get(p))])),
  list:async c=>({rows:[...docs.values()].filter(r=>r.path.startsWith(c+'/')),cursor:''}),
  write:(path,data,version,mask,stamp=[])=>({path,data,version,mask,stamp}),
  transaction:async fn=>{
   const {writes,result}=await fn('tx');
   const seen=new Set();
   for(const w of writes){assert.ok(!seen.has(w.path));seen.add(w.path);if(w.version)assert.equal(docs.get(w.path)?.version,w.version);else assert.ok(!docs.has(w.path));}
   for(const w of writes)set(w.path,{...(w.mask?docs.get(w.path).data:{}),...w.data,...Object.fromEntries(w.stamp.map(k=>[k,'server-time']))});
   return result;
  },
 };
 const payment=(id,overrides={})=>set('finance_ledger/'+id,{entryId:id,direction:'credit',category:'tuition',sourceType:'fee',sourceId:'bill',amountMinor:25000,currency:'PKR',method:'Cash',displayName:'Student',studentId:'s1',staffId:'',...overrides});
 set('finance_fee_bills/bill',{studentId:'s1',amountMinor:50000,paidMinor:40000,status:'partial'});
 payment('fee1');
 return {docs,set,payment,db};
}
const submit=(f,id='fee1',uid='principal',kind='funds_returned')=>financeCorrectionAction(f.db,uid,{action:'financeCorrectionSubmit',entryId:id,reason:'Verified accounts record',kind});
const review=(f,id='fee1',uid=OWNER,decision='approve',confirmed=true)=>financeCorrectionAction(f.db,uid,{action:'financeCorrectionReview',id,decision,note:'Reviewed evidence',confirmed});
test('fee refund approval appends opposite cash entry and restores balance only once',async()=>{
 const f=fixture(),original=structuredClone(f.docs.get('finance_ledger/fee1'));
 await assert.rejects(submit(f,'fee1','teacher'),e=>e.status===403);
 await submit(f);await submit(f);
 assert.equal(f.docs.get('finance_fee_bills/bill').data.paidMinor,40000);
 await assert.rejects(review(f,'fee1','principal'),e=>e.status===403);
 await assert.rejects(review(f,'fee1',OWNER,'approve',false),e=>e.status===400);
 await review(f);await review(f);
 assert.deepEqual(f.docs.get('finance_ledger/fee1'),original);
 assert.equal(f.docs.get('finance_fee_bills/bill').data.paidMinor,15000);
 const reversal=f.docs.get('finance_ledger/REV-fee1').data;
 assert.equal(reversal.amountMinor,25000);assert.equal(reversal.direction,'debit');
 assert.equal(reversal.sourceType,'fee_reversal');assert.equal(reversal.originalEntryId,'fee1');
 assert.equal(f.docs.get('finance_corrections/fee1').data.status,'approved');
 assert.equal(f.docs.get('finance_reversal_links/fee1').data.reversalId,'REV-fee1');
 await assert.rejects(submit(f),e=>e.status===409);
});
test('grouped salary reverses every allocation and cancels unsent salary notification',async()=>{
 const f=fixture();
 for(const [id,amount] of [['salary1',10000],['salary2',15000]]){
  f.set('finance_salary_bills/'+id,{staffId:'emp',amountMinor:amount,paidMinor:amount,status:'paid'});
  f.payment(id,{direction:'debit',sourceType:'salary',category:'salary',sourceId:id,studentId:'',staffId:'emp',salaryPaymentId:'salary1',amountMinor:amount});
 }
 f.set('school_salary_events/salary1',{status:'pending',leaseUntil:''});
 await submit(f,'salary2');await review(f,'salary1');
 for(const id of ['salary1','salary2']){
  assert.equal(f.docs.get('finance_salary_bills/'+id).data.paidMinor,0);
  assert.equal(f.docs.get('finance_salary_bills/'+id).data.status,'unpaid');
  assert.equal(f.docs.get('finance_ledger/REV-'+id).data.direction,'credit');
 }
 assert.equal(f.docs.get('school_salary_events/salary1').data.status,'cancelled');
 assert.equal(f.docs.get('finance_corrections/salary1').data.amountMinor,25000);
});
test('rejection preserves money; closed student, inconsistent balance and advance receipt fail closed',async()=>{
 const f=fixture();await submit(f);await review(f,'fee1',OWNER,'reject');
 assert.equal(f.docs.has('finance_ledger/REV-fee1'),false);
 assert.equal(f.docs.get('finance_fee_bills/bill').data.paidMinor,40000);
 await assert.rejects(review(f),e=>e.status===409);
 const g=fixture();g.set('students/s1',{active:false,status:'admitted'});
 await assert.rejects(submit(g),e=>e.status===409);
 const h=fixture();await submit(h);h.set('finance_fee_bills/bill',{studentId:'s1',amountMinor:50000,paidMinor:10000});
 await assert.rejects(review(h),e=>e.status===409);
 assert.equal(h.docs.has('finance_ledger/REV-fee1'),false);
 const i=fixture();i.payment('fee1',{quickPaymentId:'qp'});
 await assert.rejects(submit(i),e=>e.status===409);
});
test('direct expense correction creates a credit without inventing a bill',async()=>{
 const f=fixture();
 f.payment('exp',{direction:'debit',category:'expense',sourceType:'direct_expense',sourceId:'exp',studentId:''});
 await submit(f,'exp',OWNER,'recording_error');await review(f,'exp');
 assert.equal(f.docs.get('finance_ledger/REV-exp').data.direction,'credit');
 assert.equal(f.docs.get('finance_fee_bills/bill').data.paidMinor,40000);
});
