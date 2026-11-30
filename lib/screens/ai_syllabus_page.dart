import 'dart:io';
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:file_picker/file_picker.dart';
import '../data/syllabus_repository.dart';
import '../data/school_syllabus_ai.dart';

class AiSyllabusPage extends StatefulWidget{
  const AiSyllabusPage({super.key,required this.base,required this.year,required this.existing});
  final SyllabusData base,year;
  final List<SyllabusData> existing;
  @override State<AiSyllabusPage> createState()=>_AiSyllabusPageState();
}
class _AiSyllabusPageState extends State<AiSyllabusPage>{
  final first=TextEditingController(),last=TextEditingController();
  final uid=FirebaseAuth.instance.currentUser?.uid;
  String? path,name,error;int fileSize=0,duplicates=0;
  String providerWarning='';double? uploadProgress;
  String language='source',term='',stage='';
  bool busy=false,cancelled=false,consent=false,reviewed=false;
  List<SyllabusData> suggestions=[];
  final selected=<int>{};
  SchoolSyllabusAi? api;
  bool get same=>mounted&&uid!=null&&FirebaseAuth.instance.currentUser?.uid==uid;
  int get capacity=>100-widget.existing.length;
  @override void dispose(){cancelled=true;api?.close();first.dispose();last.dispose();super.dispose();}
  void _check(){if(cancelled||!same)throw StateError('Generation cancelled.');}
  String _message(Object e)=>e is FormatException?e.message:e is StateError?e.message.toString():'Unable to read the PDF or contact the AI service. Check the file and Worker deployment.';
  Future<void> _pick()async{
    if(busy)return;
    setState((){busy=true;error=null;stage='Checking local PDF…';});
    try{
      final pick=await FilePicker.platform.pickFiles(type:FileType.custom,allowedExtensions:['pdf'],withData:false);
      if(!same||pick==null)return;
      final file=pick.files.single,p=file.path;
      if(p==null)throw StateError('Choose a PDF stored on this device.');
      final size=await validateLocalAiPdf(File(p));
      if(!same)return;
      setState((){
        path=p;name=file.name;fileSize=size;first.clear();last.clear();
        suggestions=[];selected.clear();reviewed=false;consent=false;duplicates=0;providerWarning='';
      });
    }catch(e){if(same)setState(()=>error=_message(e));}
    finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> _generate()async{
    if(busy||!consent||path==null||capacity<=0)return;
    final from=first.text.trim(),to=last.text.trim(),a=int.tryParse(from),b=int.tryParse(to);
    final range=from.isNotEmpty||to.isNotEmpty;
    if(range&&(a==null||b==null||a<1||b<a||b>aiMaxPages)){
      setState(()=>error='Enter both PDF page numbers within 1–1000, or leave both blank for the full book.');return;
    }
    final file=File(path!),selectedTerm=term,selectedLanguage=language;
    setState((){busy=true;cancelled=false;error=null;stage='Uploading PDF to Gemini…';uploadProgress=0;suggestions=[];selected.clear();reviewed=false;duplicates=0;providerWarning='';});
    SchoolSyllabusAi? service;
    try{
      _check();
      service=SchoolSyllabusAi();api=service;
      final result=await service.generatePdf(base:widget.base,year:widget.year,language:selectedLanguage,term:selectedTerm,file:file,first:a,last:b,
        onUpload:(sent,total){
          if(!same||cancelled)return;
          final progress=(sent/total).clamp(0.0,1.0).toDouble();
          if(progress==1||progress-(uploadProgress??0)>=.02)setState((){
            uploadProgress=progress==1?null:progress;
            stage=progress==1?'Gemini is reading textbook pages and generating the syllabus…':'Uploading PDF · '+(progress*100).round().toString()+'%';
          });
        });
      _check();
      final unique=aiUniqueTopics(result.topics,widget.existing);
      setState((){
        suggestions=unique;duplicates=result.topics.length-unique.length;providerWarning=result.warning;
        selected.addAll(List.generate(unique.length<capacity?unique.length:capacity,(i)=>i));reviewed=true;
      });
    }catch(e){if(same)setState(()=>error=cancelled?'Generation cancelled locally. Gemini may have already received the PDF or used quota. No topics were added.':_message(e));}
    finally{service?.close();if(identical(api,service))api=null;if(mounted)setState(()=>busy=false);}
  }
  void _cancel(){setState((){cancelled=true;stage='Cancelling…';});api?.close();}
  void _add(){
    if(!same||busy||selected.isEmpty||selected.length>capacity)return;
    Navigator.pop(context,<SyllabusData>[for(var i=0;i<suggestions.length;i++)if(selected.contains(i))suggestions[i]]);
  }
  @override Widget build(BuildContext context){
    final theme=Theme.of(context);
    return PopScope(canPop:!busy,child:Scaffold(appBar:AppBar(title:const Text('AI syllabus from ebook')),body:SafeArea(child:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:1000),child:ListView(padding:const EdgeInsets.all(16),children:[
      Text(syllabusText(widget.base['subject'])+' · '+syllabusText(widget.base['className'])+' · '+syllabusText(widget.year['title']),style:theme.textTheme.titleLarge),
      const SizedBox(height:8),
      const Text('Gemini document vision reads scanned and searchable PDF textbooks, including diagrams and tables. The original PDF is transmitted to Google through the school AI Worker for temporary processing. The school app does not store the book in Firestore or R2. Only reviewed syllabus topics are saved when you save or publish.'),
      const SizedBox(height:12),
      Card(child:ListTile(leading:const Icon(Icons.picture_as_pdf_outlined),title:Text(name??'Select textbook PDF'),subtitle:Text(name==null?'Scanned or searchable PDF · up to 50 MB':(fileSize/1000000).toStringAsFixed(1)+' MB · local PDF'),trailing:OutlinedButton.icon(onPressed:busy?null:_pick,icon:const Icon(Icons.folder_open),label:const Text('Choose file')))),
      if(path!=null)...[
        const SizedBox(height:8),
        Row(children:[
          Expanded(child:TextField(controller:first,enabled:!busy,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'First PDF page (optional)',isDense:true))),
          const SizedBox(width:10),
          Expanded(child:TextField(controller:last,enabled:!busy,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'Last PDF page (optional)',isDense:true))),
        ]),
        const SizedBox(height:6),const Text('Leave both fields blank to analyse the entire book. A page range focuses the syllabus on part of the book; the entire PDF is still sent. Maximum supported PDF length is 1,000 pages. For oversized books, split the PDF before selecting.'),
        const SizedBox(height:10),
        Wrap(spacing:12,runSpacing:10,children:[
          SizedBox(width:240,child:DropdownButtonFormField<String>(initialValue:language,isExpanded:true,decoration:const InputDecoration(labelText:'Syllabus language',isDense:true),items:const [
            DropdownMenuItem(value:'source',child:Text('Original textbook language')),DropdownMenuItem(value:'English',child:Text('English')),DropdownMenuItem(value:'Urdu',child:Text('Urdu')),
          ],onChanged:busy?null:(v)=>setState(()=>language=v??'source'))),
          SizedBox(width:240,child:DropdownButtonFormField<String>(initialValue:term,isExpanded:true,decoration:const InputDecoration(labelText:'Assign topics to term',isDense:true),items:[
            const DropdownMenuItem(value:'',child:Text('Not assigned')),for(final t in (widget.year['terms'] as List? ?? []).whereType<String>().toSet())DropdownMenuItem(value:t,child:Text(t,overflow:TextOverflow.ellipsis)),
          ],onChanged:busy?null:(v)=>setState(()=>term=v??''))),
        ]),
        CheckboxListTile(contentPadding:EdgeInsets.zero,value:consent,onChanged:busy?null:(v)=>setState(()=>consent=v==true),title:const Text('I agree to send this PDF to Google Gemini for analysis.'),subtitle:const Text('Google temporarily stores the file. Deletion is requested after processing. Only upload books you may share; never upload private student records. Provider data-use policies apply.')),
        Wrap(spacing:10,runSpacing:8,children:[
          FilledButton.icon(onPressed:busy||!consent||capacity<=0?null:_generate,icon:const Icon(Icons.auto_awesome),label:const Text('Scan book & generate syllabus')),
          if(busy&&api!=null)OutlinedButton(onPressed:cancelled?null:_cancel,child:const Text('Cancel')),
        ]),
      ],
      if(busy)...[const SizedBox(height:12),LinearProgressIndicator(value:uploadProgress),Text(stage)],
      if(error!=null)Padding(padding:const EdgeInsets.symmetric(vertical:10),child:Text(error!,style:TextStyle(color:theme.colorScheme.error))),
      if(reviewed)...[
        const Divider(),Text('Review suggested topics',style:theme.textTheme.titleLarge),
        Text(suggestions.length.toString()+' unique suggestions · '+duplicates.toString()+' exact duplicates removed'),
        if(providerWarning.isNotEmpty)Card(child:ListTile(leading:const Icon(Icons.warning_amber_outlined),title:const Text('Gemini review note'),subtitle:Text(providerWarning))),
        const Text('Check chapter names, page references, learning objectives and estimated teaching periods against your textbook. Dates are not assigned. AI can miss topics or make errors.'),
        if(suggestions.isEmpty)const Text('No new topics were generated for this range. Try pages containing chapter content.'),
        if(suggestions.isNotEmpty)...[
          Text(selected.length.toString()+' selected · '+capacity.toString()+' available slots in the current draft'),
          Wrap(spacing:8,children:[
            TextButton(onPressed:busy?null:()=>setState(()=>selected.clear()),child:const Text('Clear selection')),
            TextButton(onPressed:busy?null:()=>setState((){selected.clear();selected.addAll(List.generate(suggestions.length<capacity?suggestions.length:capacity,(i)=>i));}),child:const Text('Select up to capacity')),
          ]),
          for(var i=0;i<suggestions.length;i++)Card(child:CheckboxListTile(
            value:selected.contains(i),onChanged:busy?null:(v)=>setState((){if(v==true&&selected.length<capacity){selected.add(i);}else if(v==false){selected.remove(i);}}),
            title:Text(syllabusText(suggestions[i]['chapter'])+' — '+syllabusText(suggestions[i]['topic'])),
            subtitle:Text(syllabusText(suggestions[i]['objective'])+'\n'+syllabusText(suggestions[i]['pages'])+' · '+syllabusText(suggestions[i]['periods'])+' estimated periods'+(syllabusText(suggestions[i]['term']).isEmpty?'':' · '+syllabusText(suggestions[i]['term']))),
          )),
          FilledButton.icon(onPressed:busy||selected.isEmpty||selected.length>capacity?null:_add,icon:const Icon(Icons.playlist_add),label:Text('Add '+selected.length.toString()+' selected topics to draft')),
          const Text('You can edit every topic in the normal syllabus editor before saving or publishing.'),
        ],
      ],
    ]))))));
  }
}
