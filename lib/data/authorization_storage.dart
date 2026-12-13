import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;
import 'package:file_picker/file_picker.dart';
import 'admission_storage.dart';
import 'school_user_service.dart';

const authorizationRoles=['Director','Principal','Accountant','Other authorized officer','School seal'];
class AuthorizationImage {
  const AuthorizationImage({required this.kind,required this.slot,required this.name,required this.role,required this.version});
  factory AuthorizationImage.fromJson(Map<String,dynamic> m)=>AuthorizationImage(kind:m['kind'] as String,slot:m['slot'] as int,name:m['name'] as String,role:m['role'] as String,version:m['version'] as String);
  final String kind,name,role,version;
  final int slot;
  String get label=>name+' · '+role;
}
class AppliedAuthorization {
  const AppliedAuthorization({this.signature,this.signatureBytes,this.badge,this.badgeBytes});
  final AuthorizationImage? signature,badge;
  final Uint8List? signatureBytes,badgeBytes;
  bool get isEmpty=>signatureBytes==null&&badgeBytes==null;
}
class AuthorizationStorage {
  final _auth=FirebaseAuth.instance;
  final _client=http.Client();
  static bool get canApply{
    try{return FirebaseAuth.instance.currentUser?.uid==schoolOwnerUid;}catch(_){return false;}
  }
  void _check(){if(!canApply)throw StateError('Only the school owner may access authorization images.');}
  Uri _url([String suffix='',Map<String,String>? query]){
    _check();
    final base=Uri.tryParse(AdmissionStorage.workerUrl.trim());
    if(base==null||base.scheme!='https'||base.host.isEmpty)throw StateError('Configure the HTTPS R2 Worker URL.');
    return Uri.parse(base.toString().replaceAll(RegExp(r'/+$'),'')+'/v1/authorization-images'+suffix).replace(queryParameters:query);
  }
  Future<Map<String,String>> _headers({bool png=false})async{
    _check();
    final token=await _auth.currentUser!.getIdToken();
    _check();
    if(token==null||token.isEmpty)throw StateError('Sign in again.');
    return {'Authorization':'Bearer '+token,if(png)'Content-Type':'image/png'};
  }
  void _verify(http.Response response,int expected){
    _check();
    if(response.statusCode==expected)return;
    String message='Authorization storage error ('+response.statusCode.toString()+').';
    try{final data=jsonDecode(response.body);if(data is Map&&data['error'] is String)message=data['error'] as String;}catch(_){}
    throw StateError(message);
  }
  Future<List<AuthorizationImage>> list()async{
    final response=await _client.get(_url(),headers:await _headers()).timeout(const Duration(seconds:25));
    _verify(response,200);
    final values=(jsonDecode(response.body) as Map)['items'] as List;
    return values.map((v)=>AuthorizationImage.fromJson(Map<String,dynamic>.from(v as Map))).toList();
  }
  Future<Uint8List?> pickPng()async{
    _check();
    final result=await FilePicker.platform.pickFiles(type:FileType.custom,allowedExtensions:['png'],allowMultiple:false,withData:true);
    if(result==null)return null;
    _check();
    final bytes=result.files.single.bytes;
    if(bytes==null||bytes.isEmpty||bytes.length>1024*1024)throw StateError('Choose a PNG no larger than 1 MB.');
    final codec=await ui.instantiateImageCodec(bytes);
    try{
      final frame=await codec.getNextFrame();
      try{
        if(frame.image.width>1600||frame.image.height>1600)throw StateError('Image dimensions must not exceed 1600 pixels.');
        final png=await frame.image.toByteData(format:ui.ImageByteFormat.png);
        if(png==null||png.lengthInBytes>1024*1024)throw StateError('The decoded PNG is too large.');
        return png.buffer.asUint8List(png.offsetInBytes,png.lengthInBytes);
      }finally{frame.image.dispose();}
    }finally{codec.dispose();}
  }
  Future<void> upload(String kind,int slot,String name,String role,Uint8List bytes)async{
    final response=await _client.put(_url('/'+kind+'/'+slot.toString(),{'name':name.trim(),'role':role}),headers:await _headers(png:true),body:bytes).timeout(const Duration(seconds:40));
    _verify(response,201);
  }
  Future<void> remove(AuthorizationImage image)async{
    final response=await _client.delete(_url('/'+image.kind+'/'+image.slot.toString()),headers:await _headers()).timeout(const Duration(seconds:25));
    _verify(response,204);
  }
  Future<Uint8List> download(AuthorizationImage image)async{
    final response=await _client.get(_url('/'+image.kind+'/'+image.slot.toString(),{'version':image.version}),headers:await _headers()).timeout(const Duration(seconds:25));
    _verify(response,200);
    return response.bodyBytes;
  }
  void close()=>_client.close();
}
