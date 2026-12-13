import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import '../data/staff_admin_documents.dart';
import '../data/staff_repository.dart';
import '../data/student_documents_repository.dart';
import '../data/student_id_cards.dart';
import '../data/school_errors.dart';
import 'school_print_wizard.dart';
import '../data/staff_experience_letter.dart';
import 'staff_experience_letter_dialog.dart';

class StaffDocumentGeneratorPage extends StatefulWidget{
  const StaffDocumentGeneratorPage({super.key,required this.role,this.initialGenerator=''});
  final String role,initialGenerator;
  @override State<StaffDocumentGeneratorPage> createState()=>_StaffDocumentGeneratorPageState();
}
class _StaffDocumentGeneratorPageState extends State<StaffDocumentGeneratorPage>{
  late StaffDocumentKind? _selected=StaffDocumentKind.values.where((k)=>k.name==widget.initialGenerator).firstOrNull;
  bool _busy=false;String? _error;
  static const _server=GetOptions(source:Source.server);
  Future<List<StaffMember>> _load(bool activeOnly)async{
    final base=FirebaseFirestore.instance.collection('staff');
    final query=activeOnly?base.where('active',isEqualTo:true):base;
    final rows=await query.limit(1001).get(_server).timeout(const Duration(seconds:25));
    if(rows.docs.length>1000)throw StateError('Staff directory exceeds the safe selection limit.');
    return rows.docs.map(StaffMember.fromSnapshot).where((m)=>!activeOnly||m.active).toList()
      ..sort((a,b)=>a.fullName.toLowerCase().compareTo(b.fullName.toLowerCase()));
  }
  Future<List<StaffMember>?> _pick(List<StaffMember> rows,{required bool multiple})async{
    if(rows.isEmpty)throw StateError('No eligible staff records found.');
    String q='';final selected=<String>{};
    return showDialog<List<StaffMember>>(context:context,builder:(ctx)=>StatefulBuilder(builder:(ctx,refresh)=>AlertDialog(
      title:Text(multiple?'Select staff (up to 60)':'Choose staff member'),
      content:SizedBox(width:490,height:370,child:Column(children:[
        TextField(decoration:const InputDecoration(prefixIcon:Icon(Icons.search),hintText:'Name, employee number or role'),onChanged:(v)=>refresh(()=>q=v.toLowerCase().trim())),
        const SizedBox(height:6),
        if(multiple)Text('${selected.length} selected'),
        Expanded(child:ListView(children:[for(final m in rows.where((m)=>'${m.fullName} ${m.staffNo} ${m.designation} ${staffTypes[m.roleType]??m.roleType}'.toLowerCase().contains(q)))
          if(multiple)CheckboxListTile(dense:true,value:selected.contains(m.id),title:Text(m.fullName),subtitle:Text('${m.staffNo} · ${m.designation}'),
            onChanged:(v)=>refresh((){if(v==true&&selected.length<60){selected.add(m.id);}else if(v==false){selected.remove(m.id);}}))
          else ListTile(dense:true,title:Text(m.fullName),subtitle:Text('${m.staffNo} · ${m.designation}${m.active?'':' · Inactive'}'),
            onTap:()=>Navigator.pop(ctx,[m])),
        ])),
      ])),actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Cancel')),
        if(multiple)FilledButton(onPressed:selected.isEmpty?null:()=>Navigator.pop(ctx,rows.where((m)=>selected.contains(m.id)).toList()),child:const Text('Continue')),
      ])));
  }
  Future<StaffCardOptions?> _options()async{
    final now=DateTime.now().toUtc().add(const Duration(hours:5)),issued=DateTime(now.year,now.month,now.day);
    var end=DateTime(now.year+1,now.month,now.day);
    var layout=StudentIdLayout.a4Duplex;var flip=StudentIdFlip.longEdge;
    return showDialog<StaffCardOptions>(context:context,builder:(ctx)=>StatefulBuilder(builder:(ctx,refresh)=>AlertDialog(
      title:const Text('Staff ID card options'),content:Column(mainAxisSize:MainAxisSize.min,children:[
        ListTile(title:const Text('Valid until'),subtitle:Text(end.toIso8601String().substring(0,10)),trailing:const Icon(Icons.calendar_today),onTap:()async{
          final date=await showDatePicker(context:ctx,initialDate:end,firstDate:issued,lastDate:DateTime(now.year+10));
          if(date!=null&&ctx.mounted)refresh(()=>end=date);
        }),
        DropdownButtonFormField<StudentIdLayout>(initialValue:layout,decoration:const InputDecoration(labelText:'Page layout'),items:const [
          DropdownMenuItem(value:StudentIdLayout.a4Duplex,child:Text('A4 duplex · six cards')),
          DropdownMenuItem(value:StudentIdLayout.individual,child:Text('Individual cards')),
        ],onChanged:(v){if(v!=null)refresh(()=>layout=v);}),
        if(layout==StudentIdLayout.a4Duplex)DropdownButtonFormField<StudentIdFlip>(initialValue:flip,decoration:const InputDecoration(labelText:'Duplex flip'),items:const [
          DropdownMenuItem(value:StudentIdFlip.longEdge,child:Text('Long edge')),
          DropdownMenuItem(value:StudentIdFlip.shortEdge,child:Text('Short edge')),
        ],onChanged:(v){if(v!=null)refresh(()=>flip=v);}),
        const SizedBox(height:8),const Text('The QR contains only the employee reference. Attach a photo manually; the staff directory has no photo field.'),
      ]),actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Cancel')),
        FilledButton(onPressed:()=>Navigator.pop(ctx,StaffCardOptions(issued:issued,validUntil:end,layout:layout,flip:flip)),child:const Text('Generate PDF')),
      ])));
  }
  Future<void> _generate(StaffDocumentKind kind,bool blank)async{
    if(_busy||!canManageStudentDocuments(widget.role)||(kind==StaffDocumentKind.contract&&!blank))return;
    final uid=FirebaseAuth.instance.currentUser?.uid;if(uid==null)return;
    bool same()=>mounted&&FirebaseAuth.instance.currentUser?.uid==uid;
    setState((){_busy=true;_error=null;});
    try{
      List<StaffMember> selected=[];
      if(!blank){
        final rows=await _load(kind==StaffDocumentKind.idCard||kind==StaffDocumentKind.verification);
        if(!same())return;
        final picked=await _pick(rows,multiple:kind==StaffDocumentKind.idCard);
        if(picked==null||!same())return;
        // Re-read each selected record from the server before printing.
        for(final m in picked){
          final row=await FirebaseFirestore.instance.collection('staff').doc(m.id).get(_server).timeout(const Duration(seconds:15));
          if(!same())return;
          if(!row.exists)throw StateError('Staff record is no longer available.');
          selected.add(StaffMember.fromSnapshot(row));
        }
      }
      StaffCardOptions? options;
      if(kind==StaffDocumentKind.idCard){options=await _options();if(options==null||!same())return;}
      StaffExperienceLetter? experience;
      if(kind==StaffDocumentKind.experience){
        experience=await showDialog<StaffExperienceLetter>(context:context,builder:(_)=>StaffExperienceLetterDialog(staff:selected.single));
        if(experience==null||!same())return;
      }
      final bytes=experience!=null?await StaffExperiencePdf.build(experience):
        kind==StaffDocumentKind.idCard?await StaffIdCards.build(selected,options!):
        await StaffAdminPdf.build(makeStaffDocument(kind,blank:blank,staff:selected.firstOrNull));
      if(!same())return;
      await Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>SchoolPrintWizard(bytes:bytes,
        name:kind.title+(blank?' - Blank':selected.length==1?' - '+selected.single.staffNo:''),
        idCardLayout:options==null?null:options.layout==StudentIdLayout.a4Duplex?'a4':'individual',
        idCardFlip:options?.flip==StudentIdFlip.shortEdge?'short':'long')));
    }catch(e){if(same())setState(()=>_error=schoolErrorMessage(e));}
    finally{if(mounted)setState(()=>_busy=false);}
  }
  @override Widget build(BuildContext context){
    final theme=Theme.of(context),c=theme.colorScheme;
    if(!canManageStudentDocuments(widget.role))return const Center(child:Text('Staff documents require owner or principal access.'));
    return ListView(padding:const EdgeInsets.fromLTRB(12,10,12,24),children:[
      Text('Staff identity & employment',style:theme.textTheme.titleSmall),
      const SizedBox(height:4),
      Text('Generate printable cards, forms and letters from the staff directory.',style:theme.textTheme.bodySmall),
      if(_busy)const Padding(padding:EdgeInsets.symmetric(vertical:6),child:LinearProgressIndicator()),
      if(_error!=null)Text(_error!,style:TextStyle(color:c.error)),
      for(final k in StaffDocumentKind.values)...[
        if(k==StaffDocumentKind.appointment)Padding(padding:const EdgeInsets.only(top:12,bottom:4),child:Text('Employment & correspondence',style:theme.textTheme.titleSmall)),
        Card(margin:const EdgeInsets.only(bottom:8),child:Column(children:[
          ListTile(dense:true,leading:Container(width:38,height:38,decoration:BoxDecoration(color:c.primaryContainer,borderRadius:BorderRadius.circular(10)),
            child:Icon(k==StaffDocumentKind.idCard?Icons.badge_outlined:k==StaffDocumentKind.registration?Icons.assignment_outlined:Icons.description_outlined,color:c.onPrimaryContainer,size:21)),
            title:Text(k.title,style:const TextStyle(fontWeight:FontWeight.w700)),subtitle:Text(k.description),
            trailing:Icon(_selected==k?Icons.expand_less:Icons.expand_more),onTap:_busy?null:()=>setState(()=>_selected=_selected==k?null:k)),
          if(_selected==k)Padding(padding:const EdgeInsets.fromLTRB(12,0,12,10),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
            const Divider(height:8),
            Wrap(spacing:8,runSpacing:4,children:[
              if(k.blankAllowed)OutlinedButton.icon(onPressed:_busy?null:()=>_generate(k,true),icon:const Icon(Icons.description_outlined,size:17),label:const Text('Blank PDF')),
              if(k!=StaffDocumentKind.contract)FilledButton.tonalIcon(onPressed:_busy?null:()=>_generate(k,false),icon:const Icon(Icons.picture_as_pdf_outlined,size:17),
                label:Text(k==StaffDocumentKind.idCard?'Select staff':k==StaffDocumentKind.experience?'Prepare letter':'Auto-fill PDF')),
            ]),
            if(k==StaffDocumentKind.experience)Text('Select verified dates and a performance template, or write your own paragraph. Preview and sign the letter before issuing.',style:theme.textTheme.bodySmall)
            else if(k!=StaffDocumentKind.idCard)Text('Review and complete office fields before signing. No database changes.',style:theme.textTheme.bodySmall),
          ])),
        ])),
      ],
    ]);
  }
}
