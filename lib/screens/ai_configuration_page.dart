import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import '../data/school_syllabus_ai.dart';

class AiConfigurationPage extends StatefulWidget{
 const AiConfigurationPage({super.key});
 @override State<AiConfigurationPage> createState()=>_AiConfigurationPageState();
}
class _AiConfigurationPageState extends State<AiConfigurationPage>{
 final keyField=TextEditingController(),model=TextEditingController(text:defaultGeminiModel);
 bool busy=true,configured=false,hideKey=true;String? error;
 @override void initState(){super.initState();_load();}
 @override void dispose(){keyField.dispose();model.dispose();super.dispose();}
 Future<void> _load()async{
   try{final key=await GeminiDeviceSettings.key(),m=await GeminiDeviceSettings.model();if(mounted)setState((){configured=key.isNotEmpty;model.text=m;});}
   catch(_){if(mounted)setState(()=>error='Secure device storage is unavailable or owner access is required.');}
   finally{if(mounted)setState(()=>busy=false);}
 }
 Future<void> _pasteKey() async {
   if (busy || !GeminiDeviceSettings.owner) return;
   try {
     final value = (await Clipboard.getData(Clipboard.kTextPlain))?.text?.trim();
     if (!mounted || busy || !GeminiDeviceSettings.owner) return;
     if (value == null || value.isEmpty) {
       setState(() => error = 'Clipboard is empty. Copy your Gemini API key first.');
       return;
     }
     if (value.length > 512 || RegExp(r'\s').hasMatch(value)) {
       setState(() => error = 'Copy only the API key, without spaces or other text.');
       return;
     }
     keyField.value = TextEditingValue(text: value, selection: TextSelection.collapsed(offset: value.length));
     setState(() => error = null);
   } catch (_) {
     if (mounted) setState(() => error = 'Clipboard access failed. Try the keyboard paste command or enter the key manually.');
   }
 }
 Future<void> _save()async{
   setState(()=>busy=true);
   try{
     final k=keyField.text.trim().isEmpty?await GeminiDeviceSettings.key():keyField.text.trim();
     await GeminiDeviceSettings.save(k,model.text.trim());
     if(mounted){keyField.clear();setState((){configured=true;error=null;});ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Gemini configuration saved on this device.')));}
   }catch(e){if(mounted)setState(()=>error=e is FormatException?e.message:'Unable to save secure device configuration.');}
   finally{if(mounted)setState(()=>busy=false);}
 }
 Future<void> _clear()async{
   setState(()=>busy=true);
   try{await GeminiDeviceSettings.clear();if(mounted)setState((){configured=false;keyField.clear();model.text=defaultGeminiModel;error=null;});}
   catch(_){if(mounted)setState(()=>error='Unable to remove the key from secure storage.');}
   finally{if(mounted)setState(()=>busy=false);}
 }
 @override Widget build(BuildContext context){
   if(!GeminiDeviceSettings.owner)return const Scaffold(body:Center(child:Text('Owner access required.')));
   return Scaffold(appBar:AppBar(title:const Text('AI configuration')),body:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:680),child:ListView(padding:const EdgeInsets.all(16),children:[
     Text(configured?'Gemini key configured on this device':'No Gemini key configured',style:Theme.of(context).textTheme.titleLarge),
     const Text('Automatic generation calls Google directly. The API key is stored using operating-system secure storage only, never in Firestore or the application source. A local device owner or compromised device can still access a client-side key. Use a restricted key and configure Google usage limits. Manual AI and JSON import need no key.'),
     const SizedBox(height:16),
     TextField(
       controller:keyField, enabled:!busy, obscureText:hideKey,
       enableInteractiveSelection:true, enableSuggestions:false, autocorrect:false,
       keyboardType:TextInputType.visiblePassword,
       decoration:InputDecoration(
         labelText:configured?'Replace key (optional)':'Gemini API key',
         suffixIcon:IconButton(
           tooltip:hideKey?'Show API key':'Hide API key',
           onPressed:busy?null:()=>setState(()=>hideKey=!hideKey),
           icon:Icon(hideKey?Icons.visibility_outlined:Icons.visibility_off_outlined),
         ),
       ),
     ),
     Align(alignment:Alignment.centerLeft,child:TextButton.icon(
       onPressed:busy?null:_pasteKey,
       icon:const Icon(Icons.content_paste),
       label:const Text('Paste API key'),
     )),
     const SizedBox(height:10),
     TextField(controller:model,enabled:!busy,decoration:const InputDecoration(labelText:'Gemini model ID')),
     TextButton(onPressed:busy?null:()async{try{if(!await launchUrl(Uri.parse('https://aistudio.google.com/api-keys'),mode:LaunchMode.externalApplication))throw StateError('Browser unavailable');}catch(_){if(mounted)setState(()=>error='Open aistudio.google.com/api-keys in your browser.');}},child:const Text('Create Gemini API key')),
     if(busy)const LinearProgressIndicator(),
     if(error!=null)Text(error!,style:TextStyle(color:Theme.of(context).colorScheme.error)),
     Wrap(spacing:8,children:[FilledButton(onPressed:busy?null:_save,child:const Text('Save configuration')),OutlinedButton(onPressed:busy||!configured?null:_clear,child:const Text('Remove key'))]),
   ]))));
 }
}
