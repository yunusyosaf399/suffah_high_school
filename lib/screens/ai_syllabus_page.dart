import 'dart:io';
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:file_picker/file_picker.dart';
import 'package:pdfrx/pdfrx.dart';
import '../data/syllabus_repository.dart';
import '../data/school_syllabus_ai.dart';

class AiSyllabusPage extends StatefulWidget{
  const AiSyllabusPage({super.key,required this.base,required this.year,required this.existing});
  final SyllabusData base,year;
  final List<SyllabusData> existing;
  @override State<AiSyllabusPage> createState()=>_AiSyllabusPageState();
}
class _AiSyllabusPageState extends State<AiSyllabusPage>{
  final first=TextEditingController(text:'1'),last=TextEditingController(text:'1');
  final uid=FirebaseAuth.instance.currentUser?.uid;
  String? path,name,error;int pageCount=0,blankPages=0,duplicates=0;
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
    setState((){busy=true;error=null;stage='Opening PDF locally…';});
    PdfDocument? doc;
    try{
      final pick=await FilePicker.platform.pickFiles(type:FileType.custom,allowedExtensions:['pdf'],withData:false);
      if(!same||pick==null)return;
      final file=pick.files.single,p=file.path;
      if(p==null)throw StateError('Choose a PDF stored on this device.');
      final local=File(p);
      if(await local.length()>aiMaxPdfBytes)throw StateError('Choose a PDF up to 50 MB.');
      await pdfrxFlutterInitialize();
      doc=await PdfDocument.openFile(p,useProgressiveLoading:false);
      if(!same)return;
      final count=doc.pages.length;
      if(count<1)throw StateError('The PDF is empty.');
      setState((){
        path=p;name=file.name;pageCount=count;first.text='1';last.text=(count>20?20:count).toString();
        suggestions=[];selected.clear();reviewed=false;consent=false;blankPages=0;duplicates=0;
      });
    }catch(e){if(same)setState(()=>error=_message(e));}
    finally{try{await doc?.dispose();}finally{if(mounted)setState(()=>busy=false);}}
  }
  Future<void> _generate()async{
    if(busy||!consent||path==null||capacity<=0)return;
    final a=int.tryParse(first.text.trim()),b=int.tryParse(last.text.trim());
    if(a==null||b==null||a<1||b<a||b>pageCount||b-a+1>aiMaxPages){
      setState(()=>error='Select a valid PDF page range of up to 120 pages. For large books, use multiple ranges.');return;
    }
    final file=path!,selectedTerm=term,selectedLanguage=language;
    setState((){busy=true;cancelled=false;error=null;stage='Extracting text on this device…';suggestions=[];selected.clear();reviewed=false;blankPages=0;duplicates=0;});
    PdfDocument? doc;
    SchoolSyllabusAi? service;
    try{
      if(await File(file).length()>aiMaxPdfBytes)throw StateError('PDF exceeds the 50 MB limit.');
      await pdfrxFlutterInitialize();
      doc=await PdfDocument.openFile(file,useProgressiveLoading:false);
      _check();
      if(doc.pages.length!=pageCount)throw StateError('The PDF changed. Select the file again.');
      final pages=<SyllabusData>[];
      int empty=0,chars=0;
      for(var n=a;n<=b;n++){
        _check();
        if(mounted)setState(()=>stage='Reading PDF page '+n.toString()+' of '+b.toString()+' locally…');
        final raw=await doc.pages[n-1].loadText();
        final text=(raw?.fullText??'').trim();
        if(text.isEmpty){empty++;continue;}
        chars+=text.length;
        if(chars>aiMaxBatchChars*aiMaxBatches)throw StateError('Too much text in this range. Select fewer pages and append the next range separately.');
        pages.add({'page':n,'text':text});
      }
      await doc.dispose();doc=null;
      _check();
      if(pages.isEmpty)throw StateError('No selectable text found. This may be a scanned ebook. Use a searchable PDF with OCR applied first.');
      final batches=aiBookBatches(pages);
      service=SchoolSyllabusAi();api=service;
      final result=<SyllabusData>[];
      for(var i=0;i<batches.length;i++){
        _check();
        if(mounted)setState(()=>stage='AI analysing text batch '+(i+1).toString()+' of '+batches.length.toString()+'…');
        result.addAll(await service.generate(base:widget.base,year:widget.year,language:selectedLanguage,term:selectedTerm,pages:batches[i]));
      }
      _check();
      final unique=aiUniqueTopics(result,widget.existing);
      setState((){
        suggestions=unique;blankPages=empty;duplicates=result.length-unique.length;
        selected.addAll(List.generate(unique.length<capacity?unique.length:capacity,(i)=>i));reviewed=true;
      });
    }catch(e){if(same)setState(()=>error=cancelled?'Generation cancelled. No topics were added.':_message(e));}
    finally{
      try{await doc?.dispose();}finally{service?.close();if(identical(api,service))api=null;if(mounted)setState(()=>busy=false);}
    }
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
      const Text('Choose a searchable textbook PDF. Its original file stays on this device. Only extracted text from the selected pages and academic context are sent to the Cloudflare AI service. Nothing is saved until you add topics and save or publish the syllabus. Only use materials you are authorized to process.'),
      const SizedBox(height:12),
      Card(child:ListTile(leading:const Icon(Icons.picture_as_pdf_outlined),title:Text(name??'Select textbook PDF'),subtitle:Text(name==null?'Searchable PDF, up to 50 MB':pageCount.toString()+' PDF pages · local file'),trailing:OutlinedButton.icon(onPressed:busy?null:_pick,icon:const Icon(Icons.folder_open),label:const Text('Choose file')))),
      if(path!=null)...[
        const SizedBox(height:8),
        Row(children:[
          Expanded(child:TextField(controller:first,enabled:!busy,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'First PDF page',isDense:true))),
          const SizedBox(width:10),
          Expanded(child:TextField(controller:last,enabled:!busy,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'Last PDF page',isDense:true))),
        ]),
        const SizedBox(height:6),const Text('Large books: generate in successive page ranges, up to 120 pages / 8 text batches per run. PDF page numbers include the cover.'),
        const SizedBox(height:10),
        Wrap(spacing:12,runSpacing:10,children:[
          SizedBox(width:240,child:DropdownButtonFormField<String>(initialValue:language,isExpanded:true,decoration:const InputDecoration(labelText:'Syllabus language',isDense:true),items:const [
            DropdownMenuItem(value:'source',child:Text('Original textbook language')),DropdownMenuItem(value:'English',child:Text('English')),DropdownMenuItem(value:'Urdu',child:Text('Urdu')),
          ],onChanged:busy?null:(v)=>setState(()=>language=v??'source'))),
          SizedBox(width:240,child:DropdownButtonFormField<String>(initialValue:term,isExpanded:true,decoration:const InputDecoration(labelText:'Assign topics to term',isDense:true),items:[
            const DropdownMenuItem(value:'',child:Text('Not assigned')),for(final t in (widget.year['terms'] as List? ?? []).whereType<String>().toSet())DropdownMenuItem(value:t,child:Text(t,overflow:TextOverflow.ellipsis)),
          ],onChanged:busy?null:(v)=>setState(()=>term=v??''))),
        ]),
        CheckboxListTile(contentPadding:EdgeInsets.zero,value:consent,onChanged:busy?null:(v)=>setState(()=>consent=v==true),title:const Text('I agree to send the selected textbook text to Cloudflare Workers AI.'),subtitle:const Text('Do not select books containing private student data.')),
        Wrap(spacing:10,runSpacing:8,children:[
          FilledButton.icon(onPressed:busy||!consent||capacity<=0?null:_generate,icon:const Icon(Icons.auto_awesome),label:const Text('Generate sample syllabus')),
          if(busy&&stage!='Opening PDF locally…')OutlinedButton(onPressed:cancelled?null:_cancel,child:const Text('Cancel')),
        ]),
      ],
      if(busy)...[const SizedBox(height:12),const LinearProgressIndicator(),Text(stage)],
      if(error!=null)Padding(padding:const EdgeInsets.symmetric(vertical:10),child:Text(error!,style:TextStyle(color:theme.colorScheme.error))),
      if(reviewed)...[
        const Divider(),Text('Review suggested topics',style:theme.textTheme.titleLarge),
        Text(suggestions.length.toString()+' unique suggestions · '+duplicates.toString()+' exact duplicates removed · '+blankPages.toString()+' pages without text skipped'),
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
