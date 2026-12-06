'use strict';
const {CONFIG}=require('./school_change_feed');
const {inspectDirectoryInTransaction}=require('./check_directory_readiness');
const project='demo-suffah-sync';
function guard(db,root){
 if(process.env.FIRESTORE_EMULATOR_HOST!=='127.0.0.1:8080'||db.projectId!==project)throw Error('Activation rehearsal requires isolated loopback emulator');
 if(!Object.hasOwn(CONFIG,root))throw Error('Unsupported directory');
}
// Revalidate within the same transaction, not against a stale preflight.
// Intentionally NOT a production activation command.
async function activateDirectory(db,root){
 guard(db,root);
 return db.runTransaction(async tx=>{
  const report=await inspectDirectoryInTransaction(db,tx,root);
  if(!report.ready)throw Error('Activation refused: '+report.reasons.join('; '));
  const ref=db.doc('school_sync_feeds/'+root);
  // Start a new checkpoint floor: old staging events cannot be replayed.
  tx.update(ref,{enabled:true,mode:'atomic_v1',floor:report.revision,dirty:false,rebuildRequired:false});
  return {root,enabled:true,revision:report.revision};
 },{maxAttempts:3});
}
async function rollbackDirectory(db,root){
 guard(db,root);
 return db.runTransaction(async tx=>{
  const ref=db.doc('school_sync_feeds/'+root),snap=await tx.get(ref);
  if(!snap.exists)return {root,enabled:false,changed:false};
  const h=snap.data();
  if(h.enabled===false&&h.mode==='staging_snapshot'&&h.rebuildRequired===true&&h.dirty===true)return {root,enabled:false,changed:false};
  tx.update(ref,{enabled:false,mode:'staging_snapshot',dirty:true,rebuildRequired:true});
  return {root,enabled:false,changed:true};
 },{maxAttempts:3});
}
module.exports={activateDirectory,rollbackDirectory};
