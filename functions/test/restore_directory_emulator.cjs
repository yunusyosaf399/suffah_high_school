'use strict';
const assert=require('node:assert/strict');
const {initializeApp,deleteApp}=require('firebase-admin/app');
const {getFirestore}=require('firebase-admin/firestore');
const {restoreRows}=require('../restore_school_backup');
const {publishDirectory}=require('../school_change_feed');
const {inspectDirectory}=require('../check_directory_readiness');
async function run(){
 if(process.env.FIRESTORE_EMULATOR_HOST!=='127.0.0.1:8080')throw Error('Loopback emulator required.');
 const app=initializeApp({projectId:'demo-suffah-sync'});
 const db=getFirestore(app);
 try{
  const source=db.doc('students/existing'),headRef=db.doc('school_sync_feeds/students');
  await source.create({fullName:'Keep',active:true});
  await publishDirectory(db,'students',{publish:true});
  const old=(await headRef.get()).data();
  assert.equal((await inspectDirectory(db,'students')).ready,true);
  assert.equal((await inspectDirectory(db,'staff')).ready,false);
  await headRef.update({enabled:true,mode:'atomic_v1'});
  const rows=[{path:'students/existing',data:{fullName:'Do not overwrite'}},{path:'students/restored',data:{fullName:'Restored',active:true,guardianPhone:'private'}}];
  assert.deepEqual(await restoreRows(db,rows),{restored:1,skipped:1,invalidated:['students']});
  assert.equal((await source.get()).data().fullName,'Keep');
  const disabled=(await headRef.get()).data();
  assert.equal(disabled.enabled,false);
  assert.equal(disabled.rebuildRequired,true);
  assert.equal(disabled.generation,old.generation);
  assert.equal((await inspectDirectory(db,'students')).ready,false);
  await publishDirectory(db,'students',{publish:true});
  const rebuilt=(await headRef.get()).data();
  assert.notEqual(rebuilt.generation,old.generation);
  assert.equal(rebuilt.floor,rebuilt.revision);
  assert.equal(rebuilt.rowCount,2);
  assert.equal(rebuilt.enabled,false);
  assert.equal(rebuilt.rebuildRequired,undefined);
  const shards=await headRef.collection('snapshot').get();
  assert.equal(shards.size,16);
  const projected=shards.docs.flatMap(s=>{
    assert.equal(s.data().generation,rebuilt.generation);
    return s.data().rows;
  });
  assert.equal(projected.length,2);
  assert.deepEqual(projected.find(r=>r.id==='restored'),{id:'restored',fullName:'Restored',active:true});
  assert.deepEqual(await restoreRows(db,rows),{restored:0,skipped:2,invalidated:[]});
  assert.equal((await headRef.get()).data().generation,rebuilt.generation);
  assert.equal((await inspectDirectory(db,'students')).ready,true);
  await source.update({fullName:'Changed outside feed'});
  const stale=await inspectDirectory(db,'students');
  assert.equal(stale.ready,false);
  assert.ok(stale.reasons.includes('Source and snapshot differ'));
  assert.equal((await headRef.get()).data().generation,rebuilt.generation);
  console.log('Restore invalidation, generation rebuild and read-only activation preflight passed against Firestore emulator.');
 }finally{await db.terminate();await deleteApp(app);}
}
run().catch(e=>{console.error(e);process.exitCode=1;});
