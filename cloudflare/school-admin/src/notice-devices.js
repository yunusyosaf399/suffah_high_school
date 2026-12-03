import {fail} from './policy.js';

export async function registerParentNoticeDevice(db,uid,b){
  const token=b.token;
  if(typeof token!=='string'||!/^[A-Za-z0-9_.:-]{20,512}$/.test(token))fail(400,'Invalid notification device.');
  return db.transaction(async tx=>{
    const account=await db.get('users/'+uid,tx);
    const u=account?.data;
    if(u?.role!=='parent'||u.active!==true||u.removed===true)fail(403,'Active parent account required.');
    // Owner/principal and messaging-enabled parents still register through the
    // existing client rules. This fallback does not enable message/call access.
    if(u.permissions?.messages!==false)fail(409,'Use the standard device registration.');
    const path='push_devices/'+token,old=await db.get(path,tx);
    return {writes:[db.write(path,{uid,callChannel:'school_calls',callFullscreen:false,notificationVersion:1},old?.version,null,['updatedAt'])],result:{registered:true}};
  });
}
