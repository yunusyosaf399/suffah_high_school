import test from 'node:test';
import assert from 'node:assert/strict';
import {backupConfig,backupCron,triggerBackup} from '../src/drive-backup.js';
const env={BACKUP_ENABLED:'true',BACKUP_RUN_REGION:'us-central1',BACKUP_TRIGGER_SERVICE_ACCOUNT:JSON.stringify({project_id:'suffah-high-school',client_email:'backup-trigger@suffah-high-school.iam.gserviceaccount.com',private_key:'fixture'})};
test('backup disabled by default and rejects other project and malformed region',async()=>{
 assert.equal(backupCron,'30 21 * * *');
 assert.equal(backupConfig({}),null);
 assert.equal(backupConfig({...env,BACKUP_RUN_REGION:'../../anything'}),null);
 assert.equal(backupConfig({...env,BACKUP_TRIGGER_SERVICE_ACCOUNT:'{"project_id":"other"}'}),null);
 assert.deepEqual(await triggerBackup({},()=>{throw Error('No network permitted');}),{configured:false,accepted:false});
});
test('fixed Cloud Run trigger accepts job request without claiming completion',async()=>{
 let calls=0;
 const result=await triggerBackup(env,async(url,options)=>{
  calls++;
  assert.equal(url,'https://run.googleapis.com/v2/projects/suffah-high-school/locations/us-central1/jobs/suffah-drive-backup:run');
  assert.equal(options.method,'POST');assert.equal(options.redirect,'manual');assert.equal(options.body,'{}');
  assert.equal(options.headers.Authorization,'Bearer fixture-token');
  return Response.json({name:'operations/fixture'});
 },async()=> 'fixture-token');
 assert.deepEqual(result,{configured:true,accepted:true});assert.equal(calls,1);
 await assert.rejects(triggerBackup(env,async()=>new Response('denied',{status:403}),async()=> 'fixture-token'));
 await assert.rejects(triggerBackup(env,async()=>new Response(null,{status:302,headers:{Location:'https://example.invalid/'}}),async()=> 'fixture-token'));
});
