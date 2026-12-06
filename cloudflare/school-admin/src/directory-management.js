import {active,OWNER,safeId,fail} from './policy.js';
import {directoryMutationWrites} from './directory-feed.js';

// Narrow domain endpoint: never accept arbitrary collection paths or field maps.
export async function directoryManagement(db,uid,body){
  const action=body.action;
  if(!['directoryCreateClass','directorySetClassActive'].includes(action))fail(400,'Unsupported class operation.');
  return db.transaction(async tx=>{
    const account=active(uid,(await db.get('users/'+uid,tx))?.data);
    if(uid!==OWNER&&account.role!=='principal'){
      const mode=await db.get('school_admin_control/mode',tx);
      if(account.role!=='it_admin'||mode?.data?.mode!=='development')fail(403,'Class management permission required.');
    }
    if(action==='directoryCreateClass'){
      if(typeof body.name!=='string'||typeof body.section!=='string')fail(400,'Invalid class name.');
      const name=body.name.trim(),section=body.section.trim().toUpperCase();
      const id=[name,section].filter(Boolean).join('-').toLowerCase().replace(/[^a-z0-9]+/g,'-').replace(/^-+|-+$/g,'');
      if(!name||name.length>200||section.length>80||!safeId(id))fail(400,'Enter a valid class name.');
      const path='classes/'+id;
      if(await db.get(path,tx))fail(409,'This class and section already exist.');
      const row={name,section,sortKey:[name,section].join(' ').toLowerCase(),active:true};
      const feed=await directoryMutationWrites(db,tx,path,null,row);
      return {writes:[db.write(path,row,undefined,undefined,['createdAt','updatedAt']),...feed],result:{id}};
    }
    if(!safeId(body.id)||typeof body.active!=='boolean')fail(400,'Invalid class status.');
    const path='classes/'+body.id,current=await db.get(path,tx);
    if(!current)fail(404,'Class no longer exists.');
    const patch={active:body.active};
    const feed=await directoryMutationWrites(db,tx,path,current.data,{...current.data,...patch});
    return {writes:[db.write(path,patch,current.version,['active'],['updatedAt']),...feed],result:{id:body.id,active:body.active}};
  });
}
