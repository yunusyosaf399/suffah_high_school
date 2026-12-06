import {directoryManagement} from '../src/directory-management.js';
import test from 'node:test';
import assert from 'node:assert/strict';
import {resetCommit,submit,decide} from '../src/index.js';
import {OWNER} from '../src/policy.js';
function fixture(mode='production'){
  const docs=new Map();
  let revision=0,commits=0;
  const set=(path,data)=>docs.set(path,{path,version:'v'+(++revision),data:structuredClone(data)});
  set('school_admin_control/mode',{mode});
  set('users/'+OWNER,{role:'owner',active:true});
  set('users/it',{role:'it_admin',active:true,permissions:{it_reset:true}});
  set('users/p',{role:'principal',active:true});
  set('students/s1',{fullName:'Original',searchName:'original',classId:'c1',guardianName:'Parent'});
  set('parent_children/s1',{fullName:'Original',classId:'c1'});
  const db={
    get:async path=>docs.has(path)?structuredClone(docs.get(path)):null,
    write:(path,data,version,mask)=>({path,data,version,mask}),
    remove:(path,version)=>({path,version,remove:true}),
    transaction:async fn=>{
      const {writes,result}=await fn('tx');
      for(const w of writes){
        if(w.version)assert.equal(docs.get(w.path)?.version,w.version);
        else assert.equal(docs.has(w.path),false);
      }
      for(const w of writes){
        if(w.remove){docs.delete(w.path);continue;}
        if(w.mask){
          const next={...docs.get(w.path).data};
          for(const field of w.mask){if(Object.hasOwn(w.data,field))next[field]=w.data[field];else delete next[field];}
          set(w.path,next);
        }else set(w.path,w.data);
      }
      commits++;
      return result;
    }
  };
  return {db,docs,set,get commits(){return commits;}};
}
const correction={path:'students/s1',field:'fullName',operation:'update',value:'Corrected',expectedBefore:'Original',reason:'Correct spelling'};
test('request is pending until owner approves; applies one business field and projections atomically',async()=>{
  const f=fixture();
  const r=await submit(f.db,'it',correction);
  assert.equal(f.docs.get('students/s1').data.fullName,'Original');
  await assert.rejects(decide(f.db,'p',{id:r.id,decision:'approve'}));
  await assert.rejects(decide(f.db,'it',{id:r.id,decision:'approve'}));
  const applied=await decide(f.db,OWNER,{id:r.id,decision:'approve'});
  assert.equal(applied.status,'applied');
  assert.equal(f.docs.get('students/s1').data.fullName,'Corrected');
  assert.equal(f.docs.get('students/s1').data.guardianName,'Parent');
  assert.equal(f.docs.get('parent_children/s1').data.fullName,'Corrected');
  assert.equal(f.docs.get('school_change_requests/'+r.id).data.status,'applied');
  await assert.rejects(decide(f.db,OWNER,{id:r.id,decision:'approve'}));
});
test('changed record prevents approval and never overwrites newer data',async()=>{
  const f=fixture();
  const r=await submit(f.db,'it',correction);
  f.set('students/s1',{fullName:'Newer',classId:'c1'});
  assert.equal((await decide(f.db,OWNER,{id:r.id,decision:'approve'})).status,'conflict');
  assert.equal(f.docs.get('students/s1').data.fullName,'Newer');
});
test('production blocks old reset previews, even if created before mode changed',async()=>{
  const f=fixture('development');
  f.set('development_reset_operations/preview',{uid:'it',root:'students',rows:[{path:'students/s1',version:f.docs.get('students/s1').version}],status:'preview',expires:Date.now()+10000});
  f.set('school_admin_control/mode',{mode:'production'});
  await assert.rejects(resetCommit(f.db,'it',{operationId:'preview',confirmation:'DELETE DEVELOPMENT DATA',backupConfirmed:true}));
  assert.equal(f.docs.has('students/s1'),true);
  assert.equal(f.commits,0);
});
test('a suspended requester cannot have a pending change applied',async()=>{
  const f=fixture();
  const r=await submit(f.db,'it',correction);
  f.set('users/it',{role:'it_admin',active:false});
  await assert.rejects(decide(f.db,OWNER,{id:r.id,decision:'approve'}));
  assert.equal(f.docs.get('students/s1').data.fullName,'Original');
});

const feed='school_sync_feeds/students';
const shard=feed+'/snapshot/14'; // bucket('s1') = (115*31+49)%16 = 14
function seedFeed(f,{active=true,name='Original',dirty=false}={}){
  f.set(feed,{schemaVersion:1,category:'Students',enabled:active,mode:active?'atomic_v1':'staging_snapshot',generation:'g1',revision:1,floor:1,rowCount:1,dirty});
  f.set(shard,{generation:'g1',index:14,rows:[{id:'s1',fullName:name,classId:'c1'}]});
}
test('approved name correction commits source, shard, journal and head together',async()=>{
  const f=fixture();seedFeed(f);
  const r=await submit(f.db,'it',correction);
  await decide(f.db,OWNER,{id:r.id,decision:'approve'});
  assert.equal(f.docs.get('students/s1').data.fullName,'Corrected');
  assert.equal(f.docs.get(shard).data.rows[0].fullName,'Corrected');
  assert.equal(f.docs.get(feed).data.revision,2);
  assert.deepEqual(f.docs.get(feed+'/changes/0000000000000002').data,{
    generation:'g1',revision:2,recordId:'s1',operation:'upsert',row:{fullName:'Corrected',classId:'c1'}
  });
});
test('diverged or dirty active feed rejects correction without changing source',async()=>{
  for(const options of [{name:'Stale'},{dirty:true}]){
    const f=fixture();seedFeed(f,options);
    const r=await submit(f.db,'it',correction);
    await assert.rejects(decide(f.db,OWNER,{id:r.id,decision:'approve'}),/reconciliation/);
    assert.equal(f.docs.get('students/s1').data.fullName,'Original');
    assert.equal(f.docs.get('school_change_requests/'+r.id).data.status,'pending');
    assert.equal(f.docs.get(feed).data.revision,1);
  }
});
test('staged feed is marked dirty without enabling it on approval',async()=>{
  const f=fixture();seedFeed(f,{active:false});
  const r=await submit(f.db,'it',correction);
  await decide(f.db,OWNER,{id:r.id,decision:'approve'});
  assert.equal(f.docs.get(feed).data.dirty,true);
  assert.equal(f.docs.get(feed).data.enabled,false);
  assert.equal(f.docs.get(feed).data.revision,1);
});
test('development reset disables directory feed in same commit as root deletion',async()=>{
  const f=fixture('development');seedFeed(f);
  f.set('development_reset_operations/preview',{uid:'it',root:'students',rows:[{path:'students/s1',version:f.docs.get('students/s1').version}],status:'preview',expires:Date.now()+10000});
  await resetCommit(f.db,'it',{operationId:'preview',confirmation:'DELETE DEVELOPMENT DATA',backupConfirmed:true});
  assert.equal(f.docs.has('students/s1'),false);
  assert.equal(f.docs.get(feed).data.enabled,false);
  assert.equal(f.docs.get(feed).data.dirty,true);
  assert.equal(f.docs.get(feed).data.mode,'staging_snapshot');
});

test('trusted class creation and activation preserve staging dirty state',async()=>{
  const f=fixture();
  f.set('school_sync_feeds/classes',{schemaVersion:1,category:'Classes',enabled:false,mode:'staging_snapshot',generation:'g1',revision:1,floor:1,rowCount:0});
  const r=await directoryManagement(f.db,OWNER,{action:'directoryCreateClass',name:' Grade 1 ',section:' a '});
  assert.equal(r.id,'grade-1-a');
  assert.deepEqual(f.docs.get('classes/grade-1-a').data,{name:'Grade 1',section:'A',sortKey:'grade 1 a',active:true});
  assert.equal(f.docs.get('school_sync_feeds/classes').data.dirty,true);
  await directoryManagement(f.db,'p',{action:'directorySetClassActive',id:r.id,active:false});
  assert.equal(f.docs.get('classes/'+r.id).data.active,false);
  await assert.rejects(directoryManagement(f.db,OWNER,{action:'directoryCreateClass',name:'Grade 1',section:'A'}));
});
test('trusted directory management refuses unauthorized actors without writes',async()=>{
  const f=fixture();
  f.set('users/t',{role:'teacher',active:true});
  f.set('users/disabled',{role:'principal',active:false});
  for(const uid of ['t','disabled','it','unknown']){
    await assert.rejects(directoryManagement(f.db,uid,{action:'directoryCreateClass',name:'Class 1',section:'A'}));
  }
  assert.equal(f.commits,0);
});
test('student archival preserves roster and emits matching active journal event',async()=>{
  const f=fixture();seedFeed(f);
  f.set('class_rosters/c1/students/s1',{studentId:'s1',classId:'c1',active:true,other:'preserved'});
  await directoryManagement(f.db,OWNER,{action:'directorySetStudentActive',id:'s1',active:false});
  assert.equal(f.docs.get('students/s1').data.active,false);
  assert.equal(f.docs.get('class_rosters/c1/students/s1').data.active,false);
  assert.equal(f.docs.get('class_rosters/c1/students/s1').data.other,'preserved');
  assert.equal(f.docs.get(feed).data.revision,2);
  assert.equal(f.docs.get(feed+'/changes/0000000000000002').data.row.active,false);
});
const staffKeys=['firstName','middleName','lastName','fullName','searchName','roleType','designation','phone','email','alternateEmail','whatsapp','joinDate','qualification','highestQualification','address','guardianName','dateOfBirth','gender','nationality','emergencyContactName','emergencyContactPhone','presentAddress','permanentAddress','city','postalCode','country','educationDetails','subjectSpecialization','experienceYears','previousEmployer'];
const staffFields={...Object.fromEntries(staffKeys.map(k=>[k,''])),firstName:'Example',lastName:'Teacher',roleType:'teacher',designation:'Teacher',phone:'000',joinDate:'2026-01-01'};
test('staff creation allocates unique counter and rejects injected fields',async()=>{
  const f=fixture(),year=new Date().getUTCFullYear();
  const action={action:'directoryCreateStaff',year,fields:staffFields};
  const a=await directoryManagement(f.db,OWNER,action),b=await directoryManagement(f.db,OWNER,action);
  assert.equal(a.id,'EMP-'+year+'-0001');
  assert.equal(b.id,'EMP-'+year+'-0002');
  assert.equal(f.docs.get('counters/staff_registration_'+year).data.last,2);
  assert.equal(f.docs.get('staff/'+a.id).data.fullName,'Example Teacher');
  await assert.rejects(directoryManagement(f.db,OWNER,{...action,fields:{...staffFields,active:false}}));
  assert.equal(f.docs.get('counters/staff_registration_'+year).data.last,2);
  await directoryManagement(f.db,OWNER,{action:'directoryUpdateStaff',id:a.id,fields:{...staffFields,lastName:'Updated'}});
  await directoryManagement(f.db,OWNER,{action:'directorySetStaffActive',id:a.id,active:false});
  assert.equal(f.docs.get('staff/'+a.id).data.fullName,'Example Updated');
  assert.equal(f.docs.get('staff/'+a.id).data.staffNo,a.id);
  assert.equal(f.docs.get('staff/'+a.id).data.active,false);
});
