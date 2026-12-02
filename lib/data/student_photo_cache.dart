import 'dart:collection';
import 'dart:typed_data';

/// Private in-memory session cache, not unencrypted persistent storage.
/// Coalesces concurrent requests, bounds memory and expires stale photos.
class StudentPhotoCache {
  StudentPhotoCache({this.maxEntries=600,this.maxBytes=64*1024*1024,DateTime Function()? clock})
    : _clock=clock??DateTime.now;
  static final shared=StudentPhotoCache();
  final int maxEntries,maxBytes;
  final DateTime Function() _clock;
  final _entries=LinkedHashMap<String,({Uint8List? bytes,String? path,DateTime until})>();
  final _pending=<String,({String? path,Future<Uint8List?> future})>{};
  String? _account;
  int _epoch=0,_bytes=0;
  void clear(){_epoch++;_account=null;_entries.clear();_pending.clear();_bytes=0;}
  void useAccount(String? uid){if(_account!=uid){clear();_account=uid;}}
  void invalidate(String id){
    _pending.remove(id);
    final old=_entries.remove(id);_bytes-=old?.bytes?.length??0;
  }
  Future<Uint8List?> get({required String account,required String id,String? path,required Future<Uint8List?> Function() load}){
    useAccount(account);
    if(id.isEmpty||path==''){invalidate(id);return Future.value(null);}
    final old=_entries[id];
    if(old!=null){
      if(old.until.isAfter(_clock())&&(path==null||old.path==path)){
        _entries.remove(id);_entries[id]=old;
        return Future.value(old.bytes);
      }
      _entries.remove(id);_bytes-=old.bytes?.length??0;
    }
    final pending=_pending[id];
    if(pending!=null&&(path==null||path==pending.path))return pending.future;
    final epoch=_epoch;
    late Future<Uint8List?> future;
    future=Future<Uint8List?>.sync(load).then<Uint8List?>((bytes){
      if(_account!=account||_epoch!=epoch||!identical(_pending[id]?.future,future))return null;
      final data=bytes==null||bytes.isEmpty||bytes.length>maxBytes?null:bytes;
      final previous=_entries.remove(id);_bytes-=previous?.bytes?.length??0;
      _entries[id]=(bytes:data,path:path,until:_clock().add(data==null?const Duration(minutes:2):const Duration(minutes:20)));
      _bytes+=data?.length??0;
      while(_entries.length>maxEntries||_bytes>maxBytes){
        final removed=_entries.remove(_entries.keys.first);_bytes-=removed?.bytes?.length??0;
      }
      return data;
    },onError:(Object error,StackTrace stack)=>null).whenComplete((){if(identical(_pending[id]?.future,future))_pending.remove(id);});
    _pending[id]=(path:path,future:future);return future;
  }
}
