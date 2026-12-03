import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../data/ai_vault.dart';
import '../data/exam_paper.dart';
import '../data/exam_paper_ai.dart';
import '../data/exam_paper_pdf.dart';
import 'school_print_wizard.dart';

class ExamPaperPanel extends StatefulWidget {
  const ExamPaperPanel({super.key,required this.role});
  final String role;
  @override
  State<ExamPaperPanel> createState()=>_ExamPaperPanelState();
}

class _ExamPaperPanelState extends State<ExamPaperPanel> with AutomaticKeepAliveClientMixin {
  final _uid=FirebaseAuth.instance.currentUser?.uid;
  final _title=TextEditingController(text:'Examination'),_class=TextEditingController(),
    _subject=TextEditingController(),_duration=TextEditingController(),_instructions=TextEditingController(),
    _prompt=TextEditingController(),_key=TextEditingController(),_model=TextEditingController(text:aiDefaultModels['gemini']);
  final _bank=<PaperQuestion>[];
  final _chat=<({String prompt,PaperReply reply})>[];
  final _ai=ExamPaperAi();
  Uint8List? _attachment;
  String? _filename,_mime;
  String _language='English';
  String? _notice;
  bool _busy=false,_consent=false;
  int _section=0;
  @override
  bool get wantKeepAlive=>true;
  bool get _valid=>mounted&&_uid!=null&&FirebaseAuth.instance.currentUser?.uid==_uid&&canCreateExamPaper(widget.role);
  bool get _vault=>widget.role=='owner'&&AiVault.owner;
  PaperDraft get _draft=>PaperDraft(title:_title.text.trim(),className:_class.text.trim(),
    subject:_subject.text.trim(),duration:_duration.text.trim(),instructions:_instructions.text.trim(),
    language:_language,questions:List.of(_bank));
  void _message(String text){if(mounted)setState(()=>_notice=text);}
  @override
  void dispose(){
    _ai.close();
    for(final c in [_title,_class,_subject,_duration,_instructions,_prompt,_key,_model]){c.dispose();}
    super.dispose();
  }
  Future<void> _attach()async{
    try{
      final result=await FilePicker.platform.pickFiles(type:FileType.custom,allowedExtensions:['pdf','png','jpg','jpeg']);
      if(result==null||!_valid)return;
      final picked=result.files.single;
      if(picked.size>paperFileLimit||picked.path==null)throw const FormatException('Choose a local file up to 10 MB.');
      final file=File(picked.path!);
      if(await file.length()>paperFileLimit)throw const FormatException('Choose a local file up to 10 MB.');
      final bytes=await file.readAsBytes();
      if(bytes.isEmpty||bytes.length>paperFileLimit)throw const FormatException('Invalid file size.');
      final extension=picked.extension?.toLowerCase();
      final mime=extension=='pdf'?'application/pdf':extension=='png'?'image/png':'image/jpeg';
      if(!validPaperAttachment(bytes,mime))throw const FormatException('The selected file does not match its file type.');
      if(!_valid)return;
      setState((){_attachment=bytes;_filename=picked.name;_mime=mime;_consent=false;});
    }catch(e){_message(e is FormatException?e.message.toString():'Could not read the source file.');}
  }
  Future<void> _send()async{
    if(_busy||!_valid)return;
    if(!_consent){_message('Confirm that the prompt and selected source may be sent to Gemini.');return;}
    final prompt=_prompt.text.trim();
    if(prompt.isEmpty)return;
    setState((){_busy=true;_notice=null;});
    try{
      final epoch=AiVault.instance.sessionEpoch;
      final AiProviderConfig config;
      if(_vault){
        final data=AiVault.instance.data;
        final reason=data.blockedReason('gemini');
        if(reason!=null)throw StateError('Gemini is unavailable: '+reason+'. Open Settings → AI configuration.');
        config=data.providers['gemini']!;
      }else{
        config=AiProviderConfig(provider:'gemini',key:_key.text.trim(),model:_model.text.trim());
      }
      final reply=await _ai.ask(config:config,draft:_draft,history:[
        for(final turn in _chat.reversed.take(6).toList().reversed)...[
          {'role':'user','text':turn.prompt},
          {'role':'assistant','text':jsonEncode(turn.reply.toJson())},
        ],
      ],prompt:prompt,attachment:_attachment,mime:_mime,
        sessionValid:()=>_valid&&(!_vault||(AiVault.instance.unlocked&&AiVault.instance.sessionEpoch==epoch)));
      if(!_valid)return;
      setState((){_chat.add((prompt:prompt,reply:reply));if(_chat.length>30)_chat.removeAt(0);_prompt.clear();});
    }catch(e){
      _message(e is StateError?e.message.toString():e is FormatException?'Invalid AI response or input. Review the prompt, model and source.':'Gemini request failed or timed out. Try again.');
    }finally{if(mounted)setState(()=>_busy=false);}
  }
  Future<void> _edit({PaperQuestion? question,int? index})async{
    if(!_valid||_busy)return;
    final result=await showDialog<PaperQuestion>(context:context,builder:(_)=>_QuestionEditor(question:question));
    if(result==null||!_valid)return;
    if(index==null&&_bank.length>=200){_message('Question bank is limited to 200 questions.');return;}
    setState((){if(index==null){_bank.add(result);}else{_bank[index]=result;}});
  }
  Future<void> _save()async{
    if(!_valid||_busy)return;
    try{
      final draft=PaperDraft.parse(jsonEncode(_draft.toJson()));
      final path=await FilePicker.platform.saveFile(dialogTitle:'Save local examination draft',
        fileName:'exam-paper.json',type:FileType.custom,allowedExtensions:['json'],
        bytes:Uint8List.fromList(utf8.encode(const JsonEncoder.withIndent('  ').convert(draft.toJson()))));
      if(path!=null)_message('Draft saved. Keep this confidential file in a protected local folder.');
    }catch(e){_message('Could not save the local draft. Check the field lengths and destination.');}
  }
  Future<void> _load()async{
    if(!_valid||_busy)return;
    try{
      final result=await FilePicker.platform.pickFiles(type:FileType.custom,allowedExtensions:['json']);
      if(result==null||!_valid)return;
      final picked=result.files.single;
      if(picked.path==null||picked.size>1000000)throw const FormatException('Choose a JSON draft up to 1 MB.');
      final file=File(picked.path!);
      if(await file.length()>1000000)throw const FormatException('Draft exceeds 1 MB.');
      final draft=PaperDraft.parse(await file.readAsString());
      if(!_valid)return;
      final replace=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
        title:const Text('Replace the current draft?'),content:const Text('Unsaved questions and chat will be cleared.'),
        actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancel')),
          FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Replace'))]));
      if(replace!=true||!_valid)return;
      setState((){_title.text=draft.title;_class.text=draft.className;_subject.text=draft.subject;
        _duration.text=draft.duration;_instructions.text=draft.instructions;_language=draft.language;
        _bank..clear()..addAll(draft.questions);_chat.clear();_attachment=null;_filename=null;_mime=null;_consent=false;_section=1;});
    }catch(e){_message('Could not import the draft. Choose a valid examination JSON file.');}
  }
  Future<void> _preview(bool answerKey)async{
    if(!_valid||_busy)return;
    setState(()=>_busy=true);
    try{
      final draft=PaperDraft.parse(jsonEncode(_draft.toJson()));
      final bytes=await ExamPaperPdf.build(draft,answerKey:answerKey);
      if(!_valid)return;
      await Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>SchoolPrintWizard(
        bytes:bytes,name:draft.title+(answerKey?' - answer key':' - paper'))));
    }catch(e){_message(e is FormatException?e.message.toString():'Could not generate the PDF. Check the question lengths and characters.');}
    finally{if(mounted)setState(()=>_busy=false);}
  }
  Widget _field(TextEditingController c,String label,{int lines=1,int max=100,bool secret=false})=>TextField(
    controller:c,enabled:!_busy,maxLength:max,maxLines:lines,obscureText:secret,
    decoration:InputDecoration(labelText:label,border:const OutlineInputBorder(),counterText:''));
  Widget _setup()=>Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    _field(_title,'Examination title',max:160),const SizedBox(height:8),
    _field(_class,'Class / section'),const SizedBox(height:8),_field(_subject,'Subject'),const SizedBox(height:8),
    DropdownButtonFormField<String>(initialValue:_language,decoration:const InputDecoration(labelText:'Language'),
      items:paperLanguages.map((v)=>DropdownMenuItem(value:v,child:Text(v))).toList(),
      onChanged:_busy?null:(v){if(v!=null)setState(()=>_language=v);}),
    const SizedBox(height:8),_field(_duration,'Time / duration (optional)'),const SizedBox(height:8),
    _field(_instructions,'Instructions (optional)',lines:3,max:1800),
  ]);
  Widget _question(PaperQuestion q,{int? index})=>Card(child:Padding(padding:const EdgeInsets.all(10),
    child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Text(q.type+' · '+q.marks.toString()+' marks',style:Theme.of(context).textTheme.labelMedium),
      SelectableText(q.text,textDirection:paperRtl(q.text)?TextDirection.rtl:TextDirection.ltr),
      for(final option in q.options)Text('• '+option),
      if(q.answer.isNotEmpty)Text('Answer: '+q.answer,style:Theme.of(context).textTheme.bodySmall),
      Wrap(spacing:4,children:[
        if(index==null)TextButton.icon(onPressed:_busy?null:()=>_edit(question:q),icon:const Icon(Icons.add),label:const Text('Review & add')),
        if(index!=null)...[
          TextButton.icon(onPressed:_busy?null:()=>_edit(question:q,index:index),icon:const Icon(Icons.edit),label:const Text('Edit')),
          IconButton(tooltip:'Move up',onPressed:_busy||index==0?null:()=>setState((){_bank.removeAt(index);_bank.insert(index-1,q);}),icon:const Icon(Icons.arrow_upward)),
          IconButton(tooltip:'Move down',onPressed:_busy||index==_bank.length-1?null:()=>setState((){_bank.removeAt(index);_bank.insert(index+1,q);}),icon:const Icon(Icons.arrow_downward)),
          IconButton(tooltip:'Duplicate question',onPressed:_busy||_bank.length>=200?null:()=>setState(()=>_bank.insert(index+1,q)),icon:const Icon(Icons.copy_outlined)),
          IconButton(tooltip:'Delete question',onPressed:_busy?null:()=>setState(()=>_bank.removeAt(index)),icon:const Icon(Icons.delete_outline)),
        ],
      ]),
    ])));
  Widget _chatPage()=>Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    const Text('Discuss questions with Gemini. Only reviewed questions enter the local bank.'),
    if(_class.text.trim().isEmpty||_subject.text.trim().isEmpty)TextButton.icon(
      onPressed:_busy?null:()=>setState(()=>_section=2),icon:const Icon(Icons.settings_outlined),label:const Text('Set class, subject and language first'))
    else Text('Context: '+_class.text+' · '+_subject.text+' · '+_language),
    const SizedBox(height:8),
    if(_vault)const Text('Uses the existing unlocked Gemini vault in Settings → AI configuration.')
    else...[
      const Text('Use your own Gemini API key for this session. It is never saved or shared with the school. Provider billing may apply.'),
      const SizedBox(height:8),_field(_key,'Gemini API key',secret:true,max:512),const SizedBox(height:8),_field(_model,'Gemini model ID',max:200),
    ],
    const SizedBox(height:12),
    if(_chat.isNotEmpty)Align(alignment:Alignment.centerRight,child:TextButton.icon(onPressed:_busy?null:()=>setState((){_chat.clear();_consent=false;}),icon:const Icon(Icons.delete_sweep_outlined),label:const Text('Clear chat'))),
    for(final turn in _chat)...[
      Align(alignment:Alignment.centerRight,child:Card(child:Padding(padding:const EdgeInsets.all(12),child:Text(turn.prompt)))),
      SelectableText(turn.reply.message,textDirection:paperRtl(turn.reply.message)?TextDirection.rtl:TextDirection.ltr),
      for(final q in turn.reply.questions)_question(q),
    ],
    const SizedBox(height:12),
    _field(_prompt,'Ask about your paper, questions or source',lines:3,max:6000),
    Wrap(spacing:8,crossAxisAlignment:WrapCrossAlignment.center,children:[
      OutlinedButton.icon(onPressed:_busy?null:_attach,icon:const Icon(Icons.attach_file),label:const Text('Book / chapter / image')),
      if(_filename!=null)InputChip(label:Text(_filename!,overflow:TextOverflow.ellipsis),onDeleted:_busy?null:()=>setState((){_attachment=null;_filename=null;_mime=null;_consent=false;})),
    ]),
    CheckboxListTile(value:_consent,onChanged:_busy?null:(v)=>setState(()=>_consent=v??false),
      title:const Text('Allow Gemini to process this prompt, recent chat, confirmed questions and selected source.'),
      subtitle:const Text('Files may be sent again on later turns. Do not include student records or confidential personal information.')),
    FilledButton.icon(onPressed:_busy?null:_send,icon:const Icon(Icons.send),label:const Text('Send')),
  ]);
  @override
  Widget build(BuildContext context){
    super.build(context);
    if(!_valid)return const Center(child:Text('Paper creator is not available for this account.'));
    return Column(children:[
      if(_busy)const LinearProgressIndicator(),
      Padding(padding:const EdgeInsets.all(8),child:Wrap(spacing:8,runSpacing:4,children:[
        for(final item in const [(0,'AI chat'),(1,'Question bank'),(2,'Paper settings')])
          ChoiceChip(label:Text(item.$2),selected:_section==item.$1,onSelected:_busy?null:(_)=>setState(()=>_section=item.$1)),
        TextButton.icon(onPressed:_busy?null:_save,icon:const Icon(Icons.save_outlined),label:const Text('Save local draft')),
        TextButton.icon(onPressed:_busy?null:_load,icon:const Icon(Icons.folder_open),label:const Text('Open draft')),
      ])),
      if(_notice!=null)Padding(padding:const EdgeInsets.symmetric(horizontal:12),child:Text(_notice!)),
      Expanded(child:ListView(padding:const EdgeInsets.all(12),children:[
        Text('Create paper · '+_bank.length.toString()+' questions · '+_draft.totalMarks.toString()+' marks',style:Theme.of(context).textTheme.titleMedium),
        const Text('Private workspace. Save a local draft before leaving; no school cloud storage.'),
        const SizedBox(height:10),
        if(_section==0)_chatPage(),
        if(_section==1)...[
          FilledButton.icon(onPressed:_busy?null:()=>_edit(),icon:const Icon(Icons.add),label:const Text('Add question manually')),
          for(var i=0;i<_bank.length;i++)_question(_bank[i],index:i),
          OutlinedButton(onPressed:_busy?null:()=>setState(()=>_section=2),child:const Text('Proceed to paper settings')),
        ],
        if(_section==2)...[
          _setup(),const SizedBox(height:12),
          FilledButton.icon(onPressed:_busy||_bank.isEmpty?null:()=>_preview(false),icon:const Icon(Icons.picture_as_pdf),label:const Text('Preview paper PDF')),
          OutlinedButton(onPressed:_busy||_bank.isEmpty?null:()=>_preview(true),child:const Text('Preview separate answer key')),
        ],
      ])),
    ]);
  }
}

class _QuestionEditor extends StatefulWidget {
  const _QuestionEditor({this.question});
  final PaperQuestion? question;
  @override
  State<_QuestionEditor> createState()=>_QuestionEditorState();
}
class _QuestionEditorState extends State<_QuestionEditor>{
  late String _type=widget.question?.type??'Short question';
  late final _text=TextEditingController(text:widget.question?.text??''),
    _marks=TextEditingController(text:(widget.question?.marks??1).toString()),
    _options=TextEditingController(text:widget.question?.options.join('\n')??''),
    _answer=TextEditingController(text:widget.question?.answer??'');
  String? _error;
  @override
  void dispose(){for(final c in [_text,_marks,_options,_answer]){c.dispose();}super.dispose();}
  void _confirm(){
    try{
      final q=PaperQuestion.fromJson({'type':_type,'text':_text.text,'marks':int.tryParse(_marks.text),
        'options':_options.text.split('\n').map((v)=>v.trim()).where((v)=>v.isNotEmpty).toList(),'answer':_answer.text});
      Navigator.pop(context,q);
    }catch(e){setState(()=>_error=e is FormatException?e.message.toString():'Invalid question.');}
  }
  @override
  Widget build(BuildContext context)=>AlertDialog(title:const Text('Review question'),
    content:SizedBox(width:520,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
      DropdownButtonFormField<String>(initialValue:_type,isExpanded:true,
        items:paperQuestionTypes.map((v)=>DropdownMenuItem(value:v,child:Text(v))).toList(),
        onChanged:(v){if(v!=null)setState(()=>_type=v);}),
      TextField(controller:_text,maxLines:5,maxLength:1800,decoration:const InputDecoration(labelText:'Question (Unicode math supported)')),
      TextField(controller:_marks,keyboardType:TextInputType.number,inputFormatters:[FilteringTextInputFormatter.digitsOnly],
        decoration:const InputDecoration(labelText:'Marks (1–100)')),
      TextField(controller:_options,maxLines:4,decoration:const InputDecoration(labelText:'Options, one per line (if needed)')),
      TextField(controller:_answer,maxLines:3,maxLength:1200,decoration:const InputDecoration(labelText:'Answer (optional, separate answer key)')),
      if(_error!=null)Text(_error!,style:TextStyle(color:Theme.of(context).colorScheme.error)),
    ]))),
    actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Cancel')),
      FilledButton(onPressed:_confirm,child:const Text('Confirm question'))]);
}
