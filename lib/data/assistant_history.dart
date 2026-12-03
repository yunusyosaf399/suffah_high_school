import 'dart:convert';
import 'dart:io';
import 'package:cryptography/cryptography.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:path_provider/path_provider.dart';
import 'ai_vault.dart';

class AssistantHistory {
 AssistantHistory(this.uid);
 final String uid;
 SecretKey? _key;
 List<int>? _salt;
 int _epoch=0;
 static final _aes=AesGcm.with256bits();
 void lock(){_epoch++;_key=null;_salt=null;}
 void _check(int epoch){if(epoch!=_epoch||FirebaseAuth.instance.currentUser?.uid!=uid)throw StateError('History locked.');}
 Future<File> _file(int epoch)async{
 _check(epoch);final root=await getApplicationSupportDirectory();_check(epoch);
 return File('${root.path}/assistant_history/${base64Url.encode(utf8.encode(uid))}.enc');
 }
 Future<List<Map<String,dynamic>>> unlock(String password)async{
 if(password.length<12)throw StateError('Use at least 12 characters.');
 lock();final epoch=_epoch;final f=await _file(epoch);
 final exists=await f.exists();
 if(exists&&await f.length()>24*1024*1024)throw StateError('History too large.');
 final envelope=exists?jsonDecode(await f.readAsString()) as Map:null;
 if(envelope!=null&&envelope['version']!=1)throw StateError('Unsupported history.');
 final salt=envelope==null?AiVaultCrypto.randomSalt():base64Decode(envelope['salt'] as String);
 final key=await AiVaultCrypto.derive(password,salt);
 final rows=<Map<String,dynamic>>[];
 if(envelope!=null){
 final box=SecretBox(base64Decode(envelope['ciphertext'] as String),nonce:base64Decode(envelope['nonce'] as String),mac:Mac(base64Decode(envelope['mac'] as String)));
 final plain=await _aes.decrypt(box,secretKey:key,aad:utf8.encode('assistant-history:$uid'));
 rows.addAll((jsonDecode(utf8.decode(plain)) as List).map((v)=>Map<String,dynamic>.from(v as Map)));
 }
 _check(epoch);_key=key;_salt=salt;return rows;
 }
 Future<void> save(List<Map<String,dynamic>> rows)async{
 final epoch=_epoch;final key=_key,salt=_salt;
 if(key==null||salt==null)throw StateError('Unlock history first.');
 final plain=utf8.encode(jsonEncode(rows));
 if(plain.length>16*1024*1024)throw StateError('History limit reached. Delete older chats.');
 final f=await _file(epoch);
 final box=await _aes.encrypt(plain,secretKey:key,aad:utf8.encode('assistant-history:$uid'));
 _check(epoch);await f.parent.create(recursive:true);
 final temp=File('${f.path}.tmp');
 try{
 await temp.writeAsString(jsonEncode({'version':1,'salt':base64Encode(salt),'nonce':base64Encode(box.nonce),'mac':base64Encode(box.mac.bytes),'ciphertext':base64Encode(box.cipherText)}),flush:true);
 _check(epoch);await temp.rename(f.path);
 }finally{if(await temp.exists())await temp.delete();}
 }
}
