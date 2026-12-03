import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../data/examination_repository.dart';
import '../data/school_errors.dart';
import 'paper_math_widgets.dart';
import 'math_question_wizard.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../data/exam_paper.dart';
import '../data/exam_paper_pdf.dart';
import 'school_print_wizard.dart';

class ExamPaperPanel extends StatefulWidget {
  const ExamPaperPanel({super.key,required this.role,this.staffId});
  final String role;
  final String? staffId;
  @override
  State<ExamPaperPanel> createState()=>_ExamPaperPanelState();
}

class _ExamPaperPanelState extends State<ExamPaperPanel> with AutomaticKeepAliveClientMixin {
  final _uid=FirebaseAuth.instance.currentUser?.uid;
  final _title=TextEditingController(text:'Examination'),_class=TextEditingController(),
    _subject=TextEditingController(),_duration=TextEditingController(),_instructions=TextEditingController();
  final _bank=<PaperQuestion>[];
  String _language='English';
  String? _notice;
  bool _busy=false;
  int _step=0;
  String? _selected;
  Map<String,dynamic>? _paper;
  DateTime? _date;
  late final _papers= _query().snapshots();
  Query<Map<String,dynamic>> _query(){
    final q=FirebaseFirestore.instance.collection('examinations');
    return widget.role=='teacher'?q.where('staffId',isEqualTo:widget.staffId??'').where('active',isEqualTo:true):q.where('kind',isEqualTo:'term');
  }
  String _v(Map<String,dynamic> p,String k)=>(p[k]??'').toString();
  String _name(Map<String,dynamic> p)=>_v(p,'sessionTitle').isEmpty?_v(p,'title'):_v(p,'sessionTitle');
  String _className(Map<String,dynamic> p)=>_v(p,'className').isEmpty?_v(p,'classId'):_v(p,'className');
  void _clear(){
    _bank.clear();
  }
  void _reset(){
    _clear();_selected=null;_paper=null;_date=null;_title.clear();_class.clear();_subject.clear();
    _duration.clear();_instructions.clear();_language='English';_step=0;
  }
  Future<void> _choose(String id,Map<String,dynamic> p)async{
    if(_selected==id)return;
    if(_bank.isNotEmpty){
      final ok=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:const Text('Change term paper?'),
        content:const Text('The current temporary questions will be discarded.'),
        actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancel')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Change'))]));
      if(ok!=true||!_valid)return;
    }
    setState((){
      _clear();_selected=id;_paper=p;_title.text=_name(p);_class.text=_className(p);_subject.text=_v(p,'subject');
      _duration.text=p['durationMinutes'] is num?_v(p,'durationMinutes')+' minutes':'';
      _instructions.text=_v(p,'instructions');_date=null;
      _language=_subject.text.toLowerCase().contains('urdu')||_subject.text.contains('اردو')?'Urdu':'English';
    });
  }
  Widget _choosePaper()=>StreamBuilder<QuerySnapshot<Map<String,dynamic>>>(stream:_papers,builder:(context,snapshot){
    if(snapshot.hasError)return Text(schoolErrorMessage(snapshot.error!));
    if(!snapshot.hasData)return const Center(child:CircularProgressIndicator());
    final rows=snapshot.data!.docs.where((d)=>d.data()['kind']=='term'&&_className(d.data()).isNotEmpty&&_v(d.data(),'subject').isNotEmpty).toList()
      ..sort((a,b)=>_v(b.data(),'examDate').compareTo(_v(a.data(),'examDate')));
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      const Text('Select a scheduled term, class and subject. Tests and other assessments are excluded.'),
      if(rows.isEmpty)const Text('No term papers available. Publish a term examination first.'),
      for(final row in rows)Card(child:ListTile(selected:_selected==row.id,
        leading:Icon(_selected==row.id?Icons.radio_button_checked:Icons.radio_button_off),
        title:Text(_name(row.data())),subtitle:Text(_className(row.data())+' · '+_v(row.data(),'subject')+' · '+_v(row.data(),'examDate')),
        onTap:()=>_choose(row.id,row.data()))),
    ]);
  });
  void _formatInstruction(bool bold){
    final value=_instructions.value,sel=value.selection;
    final a=sel.isValid?sel.start:value.text.length,b=sel.isValid?sel.end:value.text.length;
    if(bold){
      final selected=value.text.substring(a,b),replacement='**'+(a==b?'Bold text':selected)+'**';
      _instructions.value=TextEditingValue(text:value.text.replaceRange(a,b,replacement),selection:TextSelection(baseOffset:a+2,extentOffset:a+replacement.length-2));
    }else{
      final start=a==0?0:value.text.lastIndexOf('\n',a-1)+1;
      final end=value.text.indexOf('\n',b),stop=end<0?value.text.length:end;
      final replacement=value.text.substring(start,stop).split('\n').map((s)=>s.startsWith('- ')?s:'- '+s).join('\n');
      _instructions.value=TextEditingValue(text:value.text.replaceRange(start,stop,replacement),selection:TextSelection.collapsed(offset:start+replacement.length));
    }
    setState((){});
  }
  Future<void> _pickDate()async{
    final value=await showDatePicker(context:context,initialDate:_date??DateTime.tryParse(_v(_paper??{},'examDate'))??DateTime.now(),firstDate:DateTime(2000),lastDate:DateTime(2100,12,31));
    if(value!=null&&_valid)setState(()=>_date=value);
  }
  void _next(){
    if(_step==0&&_selected==null){_message('Select a term paper first.');return;}
    if(_step==1&&_duration.text.trim().isEmpty){_message('Enter paper time or duration.');return;}
    if(_step==2&&_instructions.text.length>1800){_message('Instructions are limited to 1800 characters.');return;}
    setState((){_step++;_notice=null;});
  }
  Future<void> _currentQuestions()async{
    await showDialog<void>(context:context,builder:(ctx)=>StatefulBuilder(builder:(ctx,refresh)=>AlertDialog(
      title:Text('Current questions · '+_draft.totalMarks.toString()+' marks'),
      content:SizedBox(width:640,child:SingleChildScrollView(child:Column(children:[
        if(_bank.isEmpty)const Text('No confirmed questions yet.'),
        for(var i=0;i<_bank.length;i++)_question(_bank[i],index:i,refresh:refresh),
      ]))),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Close'))])));
  }
  @override
  bool get wantKeepAlive=>true;
  bool get _valid=>mounted&&_uid!=null&&FirebaseAuth.instance.currentUser?.uid==_uid&&canCreateExamPaper(widget.role);
  bool get _mathSubject=>RegExp(r'math|ریاضی',caseSensitive:false).hasMatch(_subject.text);
  bool get _urdu=>_language=='Urdu';
  PaperDraft get _draft=>PaperDraft(title:_title.text.trim(),className:_class.text.trim(),
    subject:_subject.text.trim(),duration:_duration.text.trim(),instructions:_instructions.text.trim(),
    date:_date==null?'':examDateKey(_date!),language:_language,questions:List.of(_bank));
  void _message(String text){if(mounted)setState(()=>_notice=text);}
  @override
  void dispose(){
    for(final c in [_title,_class,_subject,_duration,_instructions]){c.dispose();}
    super.dispose();
  }
  Future<void> _edit({PaperQuestion? question,int? index})async{
    if(!_valid||_busy)return;
    final result=(_mathSubject||question?.type=='Mathematics')
      ?await Navigator.of(context).push<PaperQuestion>(MaterialPageRoute(builder:(_)=>MathQuestionWizard(question:question,urdu:_urdu)))
      :await showDialog<PaperQuestion>(context:context,builder:(_)=>_QuestionEditor(question:question,urdu:_urdu));
    if(result==null||!_valid)return;
    if(index==null&&_bank.length>=200){_message('Question bank is limited to 200 questions.');return;}
    setState((){if(index==null){_bank.add(result);}else{_bank[index]=result;}});
  }
  Future<void> _preview({bool finish=false})async{
    if(!_valid||_busy)return;
    setState(()=>_busy=true);
    try{
      final draft=PaperDraft.parse(jsonEncode(_draft.toJson()));
      final bytes=await ExamPaperPdf.build(draft);
      if(!_valid)return;
      final done=await Navigator.of(context).push<bool>(MaterialPageRoute(builder:(_)=>SchoolPrintWizard(bytes:bytes,name:draft.title+' - '+draft.subject,finishPaper:finish)));
      if(done==true&&finish&&_valid)setState((){_reset();_notice='Paper completed. Temporary questions cleared.';});
    }catch(e){_message(e is FormatException?e.message.toString():'Could not generate the PDF. Check the question lengths and characters.');}
    finally{if(mounted)setState(()=>_busy=false);}
  }
  Widget _field(TextEditingController c,String label,{int lines=1,int max=100,bool secret=false})=>TextField(
    controller:c,enabled:!_busy,maxLength:max,maxLines:lines,obscureText:secret,
    decoration:InputDecoration(labelText:label,border:const OutlineInputBorder(),counterText:''));
  Widget _question(PaperQuestion q,{required int index,StateSetter? refresh})=>Card(child:InkWell(onTap:_busy?null:()=>_edit(question:q,index:index),child:Padding(padding:const EdgeInsets.all(10),
    child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Text(q.type+' · '+q.marks.toString()+' marks',style:Theme.of(context).textTheme.labelMedium),
      PaperFormattedText(q.text,urdu:_urdu),
      for(final option in q.options)PaperFormattedText('• '+option,urdu:_urdu),
      if(q.answer.isNotEmpty)PaperFormattedText('Answer: '+q.answer,urdu:_urdu),
      Wrap(spacing:4,children:[
        ...[
          TextButton.icon(onPressed:_busy?null:()async{await _edit(question:q,index:index);if(mounted)refresh?.call((){});},icon:const Icon(Icons.edit),label:const Text('Edit')),
          IconButton(tooltip:'Move up',onPressed:_busy||index==0?null:(){setState((){_bank.removeAt(index);_bank.insert(index-1,q);});refresh?.call((){});},icon:const Icon(Icons.arrow_upward)),
          IconButton(tooltip:'Move down',onPressed:_busy||index==_bank.length-1?null:(){setState((){_bank.removeAt(index);_bank.insert(index+1,q);});refresh?.call((){});},icon:const Icon(Icons.arrow_downward)),
          IconButton(tooltip:'Duplicate question',onPressed:_busy||_bank.length>=200?null:(){setState(()=>_bank.insert(index+1,q));refresh?.call((){});},icon:const Icon(Icons.copy_outlined)),
          IconButton(tooltip:'Delete question',onPressed:_busy?null:(){setState(()=>_bank.removeAt(index));refresh?.call((){});},icon:const Icon(Icons.delete_outline)),
        ],
      ]),
    ]))));
  @override
  Widget build(BuildContext context){
    super.build(context);
    if(!_valid)return const Center(child:Text('Paper creator is not available for this account.'));
    final labels=['Select term paper','Paper timing','Instructions','Paper date','Add questions'];
    return Column(children:[
      if(_busy)const LinearProgressIndicator(),
      Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Text('Step '+(_step+1).toString()+' of 5 · '+labels[_step],style:Theme.of(context).textTheme.titleMedium),
        const SizedBox(height:6),LinearProgressIndicator(value:(_step+1)/5),
        if(_paper!=null)Text(_title.text+' · '+_class.text+' · '+_subject.text),
      ])),
      if(_notice!=null)Padding(padding:const EdgeInsets.symmetric(horizontal:12),child:Text(_notice!)),
      Expanded(child:ListView(key:ValueKey(_step),padding:const EdgeInsets.all(12),children:[
        if(_step==0)_choosePaper(),
        if(_step==1)...[
          _field(_duration,'Paper duration / time (e.g. 90 minutes)'),
          const SizedBox(height:12),
          DropdownButtonFormField<String>(initialValue:_language,decoration:const InputDecoration(labelText:'Paper language'),
            items:paperLanguages.map((v)=>DropdownMenuItem(value:v,child:Text(v))).toList(),
            onChanged:_busy?null:(v){if(v!=null)setState(()=>_language=v);}),
          const Text('Timing is suggested from the schedule; changes affect the PDF only.'),
        ],
        if(_step==2)...[
          const Text('Optional instructions. Select text and press Bold, or add bullets to selected lines.'),
          Wrap(children:[
            IconButton(tooltip:'Bold',onPressed:()=>_formatInstruction(true),icon:const Icon(Icons.format_bold)),
            IconButton(tooltip:'Bullets',onPressed:()=>_formatInstruction(false),icon:const Icon(Icons.format_list_bulleted)),
          ]),
          TextField(controller:_instructions,textDirection:_urdu?TextDirection.rtl:TextDirection.ltr,style:_urdu?const TextStyle(fontFamily:'PaperNastaliq',height:2):null,maxLines:6,maxLength:1800,onChanged:(_)=>setState((){}),
            decoration:const InputDecoration(labelText:'Instructions',border:OutlineInputBorder())),
          if(_instructions.text.trim().isNotEmpty)...[const Text('Preview'),PaperInstructionPreview(_instructions.text,urdu:_urdu)],
        ],
        if(_step==3)...[
          const Text('Choose a date for the PDF or skip it.'),
          ListTile(title:Text(_date==null?'No date selected':examDateKey(_date!)),trailing:const Icon(Icons.calendar_month),onTap:_pickDate),
          if(DateTime.tryParse(_v(_paper??{},'examDate'))!=null)TextButton(onPressed:()=>setState(()=>_date=DateTime.parse(_v(_paper!,'examDate'))),child:const Text('Use scheduled date')),
        ],
        if(_step==4)...[
          Text(_bank.length.toString()+' confirmed questions · '+_draft.totalMarks.toString()+' marks',style:Theme.of(context).textTheme.titleMedium),
          if(_paper?['maxMarks'] is num)Text('Scheduled marks: '+_v(_paper!,'maxMarks')),
          const Text('Create questions manually. The question bank exists only until you complete the paper.'),
          Wrap(spacing:8,runSpacing:4,children:[
            FilledButton.icon(onPressed:_busy?null:()=>_edit(),icon:const Icon(Icons.add),label:Text(_mathSubject?'Add math question':'Add question')),
            OutlinedButton.icon(onPressed:_busy?null:_currentQuestions,icon:const Icon(Icons.list_alt),label:const Text('Current questions')),
            OutlinedButton.icon(onPressed:_busy||_bank.isEmpty?null:()=>_preview(),icon:const Icon(Icons.preview),label:const Text('Preview current PDF')),
          ]),
          const SizedBox(height:12),
          if(_bank.isEmpty)const Padding(padding:EdgeInsets.all(20),child:Center(child:Text('No questions yet. Select Add question to begin.'))),
          for(var i=0;i<_bank.length;i++)_question(_bank[i],index:i),
        ],
      ])),
      Padding(padding:const EdgeInsets.all(12),child:Wrap(alignment:WrapAlignment.end,spacing:8,runSpacing:8,children:[
        if(_step>0)OutlinedButton(onPressed:_busy?null:()=>setState((){_step--;_notice=null;}),child:const Text('Back')),
        if(_step==3)TextButton(onPressed:_busy?null:()=>setState((){_date=null;_step=4;_notice=null;}),child:const Text('Skip date')),
        if(_step<4)FilledButton(onPressed:_busy?null:_next,child:const Text('Next')),
        if(_step==4)FilledButton.icon(onPressed:_busy||_bank.isEmpty?null:()=>_preview(finish:true),icon:const Icon(Icons.picture_as_pdf),label:const Text('Finalize paper')),
      ])),
    ]);
  }

}

class _QuestionEditor extends StatefulWidget {
  const _QuestionEditor({this.question,required this.urdu});
  final bool urdu;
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
      TextField(controller:_text,textDirection:widget.urdu?TextDirection.rtl:TextDirection.ltr,style:widget.urdu?const TextStyle(fontFamily:'PaperNastaliq',height:2):null,maxLines:5,maxLength:1800,onChanged:(_)=>setState((){}),decoration:const InputDecoration(labelText:'Question')),
      const Align(alignment:Alignment.centerLeft,child:Text('Preview')),
      Container(width:double.infinity,padding:const EdgeInsets.all(10),decoration:BoxDecoration(border:Border.all(color:Theme.of(context).dividerColor)),child:PaperFormattedText(_text.text,urdu:widget.urdu)),
      TextField(controller:_marks,keyboardType:TextInputType.number,inputFormatters:[FilteringTextInputFormatter.digitsOnly],
        decoration:const InputDecoration(labelText:'Marks (1–100)')),
      TextField(controller:_options,textDirection:widget.urdu?TextDirection.rtl:TextDirection.ltr,style:widget.urdu?const TextStyle(fontFamily:'PaperNastaliq',height:2):null,maxLines:4,decoration:const InputDecoration(labelText:'Options, one per line (if needed)')),
      TextField(controller:_answer,textDirection:widget.urdu?TextDirection.rtl:TextDirection.ltr,style:widget.urdu?const TextStyle(fontFamily:'PaperNastaliq',height:2):null,maxLines:3,maxLength:1200,decoration:const InputDecoration(labelText:'Answer (optional, separate answer key)')),
      if(_error!=null)Text(_error!,style:TextStyle(color:Theme.of(context).colorScheme.error)),
    ]))),
    actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Cancel')),
      FilledButton(onPressed:_confirm,child:const Text('Confirm question'))]);
}
