import 'dart:typed_data';
import 'package:flutter/material.dart';
import '../data/authorization_storage.dart';

class AuthorizationSettingsPage extends StatefulWidget {
  const AuthorizationSettingsPage({super.key});
  @override State<AuthorizationSettingsPage> createState()=>_AuthorizationSettingsPageState();
}
class _AuthorizationSettingsPageState extends State<AuthorizationSettingsPage>{
  final _storage=AuthorizationStorage();
  List<AuthorizationImage> _items=[];
  bool _busy=true;
  String? _error;
  @override void initState(){super.initState();_reload();}
  @override void dispose(){_storage.close();super.dispose();}
  Future<void> _reload()async{
    if(!mounted)return;
    setState((){_busy=true;_error=null;});
    try{final items=await _storage.list();if(mounted)setState(()=>_items=items);}
    catch(e){if(mounted)setState(()=>_error=e.toString());}
    finally{if(mounted)setState(()=>_busy=false);}
  }
  Future<void> _edit(String kind,int slot,AuthorizationImage? old)async{
    final name=TextEditingController(text:old?.name??'');
    String role=old?.role??(kind=='badge'?'School seal':'Principal');
    bool approved=false;
    final result=await showDialog<({String name,String role})>(context:context,builder:(ctx)=>StatefulBuilder(builder:(ctx,change)=>AlertDialog(
      title:Text(old==null?'Add '+kind:'Replace '+kind),
      content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
        TextField(controller:name,maxLength:80,decoration:const InputDecoration(labelText:'Authorized name / seal title'),onChanged:(_)=>change((){})),
        DropdownButtonFormField<String>(initialValue:role,decoration:const InputDecoration(labelText:'Designation / type'),
          items:[for(final item in authorizationRoles.where((r)=>kind=='badge'||r!='School seal'))DropdownMenuItem(value:item,child:Text(item))],
          onChanged:(v){if(v!=null)change(()=>role=v);}),
        CheckboxListTile(contentPadding:EdgeInsets.zero,value:approved,onChanged:(v)=>change(()=>approved=v??false),
          title:const Text('I have permission to store and apply this authorized image.')),
        const Text('PNG only, up to 10 MB and 4096 × 4096 pixels. Large images are optimized for printing. A transparent background is recommended.'),
      ])),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Cancel')),
        FilledButton(onPressed:approved&&name.text.trim().isNotEmpty?()=>Navigator.pop(ctx,(name:name.text.trim(),role:role)):null,child:const Text('Choose PNG'))],
    )));
    name.dispose();
    if(result==null||!mounted)return;
    setState((){_busy=true;_error=null;});
    try{
      final png=await _storage.pickPng();
      if(png!=null&&mounted)await _storage.upload(kind,slot,result.name,result.role,png);
      if(mounted)await _reload();
    }catch(e){if(mounted)setState(()=>_error=e.toString());}
    finally{if(mounted)setState(()=>_busy=false);}
  }
  Future<void> _delete(AuthorizationImage item)async{
    final yes=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:const Text('Delete authorization image?'),content:Text(item.label+'\nPreviously exported PDFs will not change.'),actions:[
      TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancel')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Delete'))]));
    if(yes!=true||!mounted)return;
    setState((){_busy=true;_error=null;});
    try{await _storage.remove(item);if(mounted)await _reload();}
    catch(e){if(mounted)setState(()=>_error=e.toString());}
    finally{if(mounted)setState(()=>_busy=false);}
  }
  Future<void> _view(AuthorizationImage item)async{
    try{
      final image=await _storage.download(item);
      if(!mounted||!AuthorizationStorage.canApply)return;
      await showDialog<void>(context:context,builder:(ctx)=>AlertDialog(title:Text(item.label),content:Image.memory(image,width:240,height:120,fit:BoxFit.contain),actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Close'))]));
      await MemoryImage(image).evict();
    }catch(e){if(mounted)setState(()=>_error=e.toString());}
  }
  @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:const Text('Authorized signatures & seals'),actions:[IconButton(onPressed:_busy?null:_reload,icon:const Icon(Icons.refresh))]),
    body:!AuthorizationStorage.canApply?const Center(child:Text('Owner access required.')):ListView(padding:const EdgeInsets.all(16),children:[
      const Text('Private school authorization library. Up to three signatures and three badges / stamps. Only the owner can apply these images. They are visual electronic signatures, not cryptographic PDF signatures.'),
      if(_busy)const LinearProgressIndicator(),
      if(_error!=null)Text(_error!,style:TextStyle(color:Theme.of(context).colorScheme.error)),
      for(final kind in ['signature','badge'])...[
        Padding(padding:const EdgeInsets.only(top:16,bottom:6),child:Text(kind=='signature'?'Authorized signatures':'School badges / seals',style:Theme.of(context).textTheme.titleMedium)),
        for(var slot=1;slot<=3;slot++)_slot(kind,slot),
      ],
    ]));
  Widget _slot(String kind,int slot){
    final item=_items.where((e)=>e.kind==kind&&e.slot==slot).firstOrNull;
    return Card(child:ListTile(
      leading:Icon(kind=='signature'?Icons.draw_outlined:Icons.verified_outlined),
      title:Text(item?.label??'Slot '+slot.toString()+' — empty'),
      subtitle:Text(item==null?'Add an authorized PNG':'Stored privately in R2'),
      onTap:_busy||item==null?null:()=>_view(item),
      trailing:Wrap(children:[
        IconButton(tooltip:item==null?'Add':'Replace',onPressed:_busy?null:()=>_edit(kind,slot,item),icon:Icon(item==null?Icons.add:Icons.edit_outlined)),
        if(item!=null)IconButton(tooltip:'Delete',onPressed:_busy?null:()=>_delete(item),icon:const Icon(Icons.delete_outline)),
      ]),
    ));
  }
}
/// Returns null when cancelled. Empty authorization means manual signature.
/// Never implicitly select a stored signature or seal.
Future<AppliedAuthorization?> chooseDocumentAuthorization(BuildContext context,{String title='Sign document'})async{
  if(!AuthorizationStorage.canApply)return const AppliedAuthorization();
  final mode=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
    title:Text(title),content:const Text('Leave the signature and stamp blank for handwritten signing, or explicitly apply owner-authorized images.'),
    actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Cancel')),
      OutlinedButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Sign manually')),
      FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Sign electronically'))]));
  if(mode==null)return null;
  if(!mode)return const AppliedAuthorization();
  if(!context.mounted)return null;
  final storage=AuthorizationStorage();
  try{
    final result=await showDialog<AppliedAuthorization>(context:context,builder:(_)=>_AuthorizationPicker(storage:storage));
    return result;
  }finally{storage.close();}
}
class _AuthorizationPicker extends StatefulWidget{
  const _AuthorizationPicker({required this.storage});
  final AuthorizationStorage storage;
  @override State<_AuthorizationPicker> createState()=>_AuthorizationPickerState();
}
class _AuthorizationPickerState extends State<_AuthorizationPicker>{
  late final _future=widget.storage.list();
  AuthorizationImage? _signature,_badge;
  bool _approved=false,_busy=false;
  String? _error;
  Future<void> _apply()async{
    if(_busy||!_approved||(_signature==null&&_badge==null))return;
    setState((){_busy=true;_error=null;});
    try{
      final signature=_signature,badge=_badge;
      final Uint8List? sign=signature==null?null:await widget.storage.download(signature);
      final Uint8List? seal=badge==null?null:await widget.storage.download(badge);
      if(!mounted||!AuthorizationStorage.canApply)return;
      Navigator.pop(context,AppliedAuthorization(signature:signature,signatureBytes:sign,badge:badge,badgeBytes:seal));
    }catch(e){if(mounted)setState(()=>_error=e.toString());}
    finally{if(mounted)setState(()=>_busy=false);}
  }
  @override Widget build(BuildContext context)=>AlertDialog(title:const Text('Select authorized images'),content:FutureBuilder<List<AuthorizationImage>>(
    future:_future,builder:(context,snapshot){
      if(snapshot.hasError)return Text(snapshot.error.toString());
      if(!snapshot.hasData)return const Center(child:CircularProgressIndicator());
      final items=snapshot.data!;
      if(items.isEmpty)return const Text('No authorization images saved. Add them from Settings first.');
      Widget select(String kind,AuthorizationImage? selected,ValueChanged<AuthorizationImage?> change)=>DropdownButtonFormField<AuthorizationImage>(
        initialValue:selected,isExpanded:true,decoration:InputDecoration(labelText:kind=='signature'?'Signature':'Badge / seal'),
        items:[const DropdownMenuItem<AuthorizationImage>(value:null,child:Text('None / manual')),for(final item in items.where((i)=>i.kind==kind))DropdownMenuItem(value:item,child:Text(item.label,overflow:TextOverflow.ellipsis))],
        onChanged:_busy?null:change);
      return SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
        select('signature',_signature,(v)=>setState(()=>_signature=v)),
        select('badge',_badge,(v)=>setState(()=>_badge=v)),
        CheckboxListTile(contentPadding:EdgeInsets.zero,value:_approved,onChanged:_busy?null:(v)=>setState(()=>_approved=v??false),title:const Text('I authorize applying these images to this document.')),
        if(_busy)const LinearProgressIndicator(),if(_error!=null)Text(_error!),
      ]));
    }),actions:[TextButton(onPressed:_busy?null:()=>Navigator.pop(context),child:const Text('Cancel')),
    FilledButton(onPressed:_busy||!_approved||(_signature==null&&_badge==null)?null:_apply,child:const Text('Apply selected images'))]);
}
