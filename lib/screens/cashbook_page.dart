import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import '../data/finance_document_reports.dart';
import '../data/finance_models.dart';
import '../data/school_errors.dart';
import 'school_print_wizard.dart';

class CashbookPage extends StatefulWidget{
  const CashbookPage({super.key,required this.role,this.salaryOnly=false,this.embedded=false});
  final String role;final bool salaryOnly,embedded;
  @override State<CashbookPage> createState()=>_CashbookPageState();
}
class _CashbookPageState extends State<CashbookPage>{
  late final _repo=FinanceDocumentRepository();
  late final _uid=FirebaseAuth.instance.currentUser?.uid;
  late Future<List<CashbookEntry>> _future=_repo.ledger(sourceType:widget.salaryOnly?'salary':null);
  String _query='',_error='';bool _printing=false;
  bool get _same=>mounted&&_uid!=null&&FirebaseAuth.instance.currentUser?.uid==_uid;
  void _reload()=>setState((){_error='';_future=_repo.ledger(sourceType:widget.salaryOnly?'salary':null);});
  Future<void> _print(List<CashbookEntry> rows,{CashbookEntry? payment})async{
    if(_printing||!_same)return;
    final query=_query;
    setState((){_printing=true;_error='';});
    try{
      if(payment==null&&rows.length>5000)throw StateError('Filter to at most 5,000 transactions per PDF.');
      final bytes=payment==null?await FinanceReportPdf.build(cashbookPrint(rows,query)):
        await FinanceReportPdf.salary(payment,await _repo.salaryBill(payment));
      if(!_same)return;
      await Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>SchoolPrintWizard(bytes:bytes,
        name:payment==null?'Cashbook and transaction ledger':'Salary slip - '+payment.entry.id)));
    }catch(e){if(_same)setState(()=>_error=schoolErrorMessage(e));}
    finally{if(mounted)setState(()=>_printing=false);}
  }
  Widget _metric(String label,String amount,Color c)=>Expanded(child:Card(margin:const EdgeInsets.all(3),child:Padding(padding:const EdgeInsets.all(9),
    child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Text(label,style:Theme.of(context).textTheme.labelSmall),
      const SizedBox(height:4),FittedBox(fit:BoxFit.scaleDown,alignment:Alignment.centerLeft,child:Text(amount,style:TextStyle(fontSize:16,fontWeight:FontWeight.w700,color:c))),
    ]))));
  Widget _entry(CashbookEntry r){
    final e=r.entry,c=Theme.of(context).colorScheme,incoming=e.direction=='credit';
    final color=incoming?(Theme.of(context).brightness==Brightness.dark?Colors.green.shade300:Colors.green.shade700):c.error;
    final name=e.displayName.isEmpty?r.type:e.displayName;
    return Card(margin:const EdgeInsets.symmetric(horizontal:10,vertical:3),child:ExpansionTile(
      leading:CircleAvatar(radius:17,backgroundColor:color.withValues(alpha:.12),child:Icon(incoming?Icons.south_west:Icons.north_east,color:color,size:18)),
      title:Text(name,style:const TextStyle(fontWeight:FontWeight.w600)),
      subtitle:Text(r.type+' · '+ledgerDay(e.createdAt)+' · '+e.method,style:Theme.of(context).textTheme.bodySmall),
      trailing:Text((incoming?'+':'−')+financeMoney(e.amountMinor),style:TextStyle(color:color,fontWeight:FontWeight.w700)),
      children:[Padding(padding:const EdgeInsets.fromLTRB(14,0,14,12),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        for(final v in [('Transaction ID',e.id),('Direction',e.direction),('Category',e.category+' '+e.subcategory+' '+r.expenseCategory),
          ('Posted month',e.postedMonth),('Billing month',r.billMonth),('Payer',e.payerName),('Recipient',e.recipientName),
          ('Class',r.className),('Student reference',r.studentId),('Employee reference',r.staffId),('Source ID',e.sourceId),
          ('Quick Pay reference',r.quickPaymentId),('Payment reference',e.reference),('Recorded by',e.createdBy),('Description',e.description)])
          if(v.$2.trim().isNotEmpty)Padding(padding:const EdgeInsets.symmetric(vertical:3),child:Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
            SizedBox(width:115,child:Text(v.$1,style:Theme.of(context).textTheme.bodySmall)),Expanded(child:SelectableText(v.$2)),
          ])),
        if(e.sourceType=='salary')OutlinedButton.icon(onPressed:_printing?null:()=>_print([],payment:r),icon:const Icon(Icons.picture_as_pdf_outlined),label:const Text('Salary slip · two copies')),
      ]))],
    ));
  }
  @override Widget build(BuildContext context){
    if(!['owner','principal'].contains(widget.role))return const Center(child:Text('Finance access required.'));
    final c=Theme.of(context).colorScheme;
    final body=FutureBuilder<List<CashbookEntry>>(future:_future,builder:(context,snapshot){
      if(snapshot.connectionState!=ConnectionState.done)return const Center(child:CircularProgressIndicator());
      if(snapshot.hasError)return Center(child:Column(mainAxisSize:MainAxisSize.min,children:[Text(schoolErrorMessage(snapshot.error!)),TextButton(onPressed:_reload,child:const Text('Retry'))]));
      final all=snapshot.data!,rows=all.where((r)=>cashbookMatches(r,_query)).toList(),total=CashbookTotals.of(rows);
      return Column(children:[
        Padding(padding:const EdgeInsets.fromLTRB(10,8,10,4),child:Row(children:[
          Expanded(child:TextField(onChanged:(v)=>setState(()=>_query=v),decoration:const InputDecoration(isDense:true,prefixIcon:Icon(Icons.search),hintText:'Name, type, Dec 2026, reference…'))),
          IconButton(onPressed:_printing?null:_reload,tooltip:'Refresh cashbook',icon:const Icon(Icons.refresh)),
          IconButton(onPressed:_printing||rows.isEmpty?null:()=>_print(rows),tooltip:'Export matching transactions PDF',icon:const Icon(Icons.picture_as_pdf_outlined)),
        ])),
        Row(children:[_metric('Credit / cash in',financeMoney(total.credit),Theme.of(context).brightness==Brightness.dark?Colors.green.shade300:Colors.green.shade700),
          _metric('Debit / cash out',financeMoney(total.debit),c.error),_metric('Net movement',financeMoney(total.net),c.primary)]),
        Padding(padding:const EdgeInsets.symmetric(horizontal:12,vertical:5),child:Text('${rows.length} of ${all.length} recorded transactions · Finance ledger only · Net is not cash on hand',style:Theme.of(context).textTheme.bodySmall)),
        if(_printing)const LinearProgressIndicator(),
        if(_error.isNotEmpty)Text(_error,style:TextStyle(color:c.error)),
        Expanded(child:rows.isEmpty?const Center(child:Text('No matching transactions.')):ListView.builder(itemCount:rows.length,itemBuilder:(_,i)=>_entry(rows[i]))),
      ]);
    });
    return widget.embedded?body:Scaffold(appBar:AppBar(title:Text(widget.salaryOnly?'Salary payment slips':'Cashbook & transaction ledger')),body:body);
  }
}
