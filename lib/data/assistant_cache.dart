import 'dart:convert';
import 'dart:io';
import 'package:cryptography/cryptography.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:path_provider/path_provider.dart';
import 'ai_vault.dart';

/// Local encrypted snapshot store. Passphrase is never persisted.
/// No Firestore download or provider transmission occurs in this layer.
class AssistantCache {
 AssistantCache(this.uid);
 final String uid;
 static final _cipher=AesGcm.with256bits();
 void _check(){if(FirebaseAuth.instance.currentUser?.uid!=uid)throw StateError('Account changed.');}
 Future<File> _file()async{
 _check();
 final root=await getApplicationSupportDirectory();
 _check();
 final name=base64Url.encode(utf8.encode(uid));
 return File('${root.path}/assistant_cache/$name.enc');
 }
 Future<int> size()async{final f=await _file();return await f.exists()?await f.length():0;}
 Future<void> clear()async{final f=await _file();_check();if(await f.exists())await f.delete();}
 Future<void> save(Map<String,dynamic> records,String passphrase)async{
 if(passphrase.length<12)throw const FormatException('Use at least 12 characters.');
 final f=await _file();
 final salt=AiVaultCrypto.randomSalt();
 final key=await AiVaultCrypto.derive(passphrase,salt);
 final plain=utf8.encode(jsonEncode(records));
 if(plain.length>32*1024*1024)throw StateError('Cache exceeds 32 MB. Select a smaller period.');
 final box=await _cipher.encrypt(plain,secretKey:key,aad:utf8.encode(uid));
 _check();
 await f.parent.create(recursive:true);
 final temp=File('${f.path}.tmp');
 try{
 await temp.writeAsString(jsonEncode({'version':1,'salt':base64Encode(salt),'nonce':base64Encode(box.nonce),'mac':base64Encode(box.mac.bytes),'ciphertext':base64Encode(box.cipherText)}),flush:true);
 _check();await temp.rename(f.path);
 }finally{if(await temp.exists())await temp.delete();}
 }
 Future<Map<String,dynamic>> read(String passphrase)async{
 final f=await _file();
 if(!await f.exists())return {};
 if(await f.length()>48*1024*1024)throw StateError('Invalid cache size.');
 final data=jsonDecode(await f.readAsString()) as Map;
 if(data['version']!=1)throw const FormatException('Unsupported cache version.');
 final key=await AiVaultCrypto.derive(passphrase,base64Decode(data['salt'] as String));
 final box=SecretBox(base64Decode(data['ciphertext'] as String),nonce:base64Decode(data['nonce'] as String),mac:Mac(base64Decode(data['mac'] as String)));
 final plain=await _cipher.decrypt(box,secretKey:key,aad:utf8.encode(uid));
 _check();return Map<String,dynamic>.from(jsonDecode(utf8.decode(plain)) as Map);
 }
}
