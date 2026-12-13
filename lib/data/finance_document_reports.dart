import 'dart:typed_data';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show compute;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'analytics_period.dart';
import 'finance_models.dart';
import 'school_print_assets.dart';
import 'authorization_storage.dart';
import 'school_print_identity.dart';
import 'student_documents_repository.dart';

String ledgerDay(DateTime? d)=>d==null?'Not recorded':d.toUtc().add(const Duration(hours:5)).toIso8601String().substring(0,10);
String ledgerTime(DateTime? d){
  if(d==null)return 'Not recorded';
  final pk=d.toUtc().add(const Duration(hours:5));
  final h=pk.hour%12==0?12:pk.hour%12;
  return '${ledgerDay(d)} · ${h.toString().padLeft(2,'0')}:${pk.minute.toString().padLeft(2,'0')}:${pk.second.toString().padLeft(2,'0')} ${pk.hour<12?'AM':'PM'} PKT';
}
String ledgerType(String s)=>switch(s){'fee'=>'Fee payment','fee_advance'=>'Fee advance','salary'=>'Salary payment','direct_expense'=>'Direct expense','recurring_expense'=>'Recurring expense',_=>s.replaceAll('_',' ')};

class CashbookEntry {
  const CashbookEntry(this.entry,{this.billMonth='',this.studentId='',this.staffId='',this.className='',this.expenseCategory='',this.quickPaymentId=''});
  factory CashbookEntry.fromSnapshot(DocumentSnapshot<Map<String,dynamic>> d){
    final m=d.data()??(throw StateError('Transaction is unavailable.'));
    String s(String k)=>(m[k]??'').toString();
    final e=FinanceEntry.fromSnapshot(d);
    if(!['credit','debit'].contains(e.direction)||e.amountMinor<=0)throw StateError('Invalid cash ledger entry: '+d.id);
    return CashbookEntry(e,billMonth:s('billMonth'),studentId:s('studentId'),staffId:s('staffId'),className:s('className'),expenseCategory:s('expenseCategory'),quickPaymentId:s('quickPaymentId'));
  }
  final FinanceEntry entry;
  final String billMonth,studentId,staffId,className,expenseCategory,quickPaymentId;
  String get type=>ledgerType(entry.sourceType);
  String get searchText=>[
    entry.id,entry.direction,entry.direction=='credit'?'income received cash in':'expense paid cash out',
    type,entry.category,entry.subcategory,expenseCategory,entry.displayName,entry.description,
    entry.payerName,entry.recipientName,entry.reference,entry.method,entry.sourceId,studentId,staffId,className,quickPaymentId,
    entry.postedMonth,financeMonthLabel(entry.postedMonth),billMonth,financeMonthLabel(billMonth),ledgerTime(entry.createdAt),financeMoney(entry.amountMinor),
  ].join(' ').toLowerCase().replaceAll('_',' ');
}
/// Every whitespace-separated term must match. Exact month words/abbreviations
/// match the posted or billed month, rather than fragments of a person's name.
bool cashbookMatches(CashbookEntry row,String query,{String recorder=''}){
  final e=row.entry,hay=row.searchText+' '+recorder.toLowerCase();
  final tokens=query.toLowerCase().trim().split(RegExp(r'\s+')).where((t)=>t.isNotEmpty);
  final periodTerms=<String>[],other=<String>[];
  for(final token in tokens){
    if(financeSearchMonth(token,defaultYear:2000)!=null||RegExp(r'^\d{4}$').hasMatch(token)){periodTerms.add(token);}else{other.add(token);}
  }
  final periods=[e.postedMonth,row.billMonth];
  bool matchesPeriod(String period,String token){
    if(RegExp(r'^\d{4}$').hasMatch(token))return period.startsWith(token+'-');
    final iso=financeSearchMonth(token,defaultYear:2000)!;
    return RegExp(r'^\d{4}-').hasMatch(token)?period==iso:period.length==7&&period.substring(5)==iso.substring(5);
  }
  if(periodTerms.isNotEmpty&&!periods.any((p)=>periodTerms.every((t)=>matchesPeriod(p,t))))return false;
  return other.every((token)=>token=='credit'||token=='debit'?e.direction==token:hay.contains(token));
}
class CashbookTotals{
  const CashbookTotals(this.credit,this.debit);
  factory CashbookTotals.of(Iterable<CashbookEntry> rows){
    var c=0,d=0;
    for(final r in rows){if(r.entry.direction=='credit'){c+=r.entry.amountMinor;}else if(r.entry.direction=='debit'){d+=r.entry.amountMinor;}else{throw StateError('Unknown transaction direction.');}}
    return CashbookTotals(c,d);
  }
  final int credit,debit;
  int get net=>credit-debit;
}
class FinanceDocumentRepository{
  final _db=FirebaseFirestore.instance;
  final _auth=FirebaseAuth.instance;
  String get _uid=>_auth.currentUser?.uid??(throw StateError('Sign in again.'));
  static const _server=GetOptions(source:Source.server);
  Future<List<CashbookEntry>> ledger({int? year,String? sourceType})async{
    final account=_uid;
    void check(){if(_uid!=account)throw StateError('School account changed.');}
    Query<Map<String,dynamic>> q=_db.collection('finance_ledger');
    // Use a single indexed period OR a source type, never a composite fallback.
    if(year!=null)q=AnalyticsPeriod(AnalyticsScope.year,year,1).constrain(q,'postedMonth');
    else if(sourceType!=null)q=q.where('sourceType',isEqualTo:sourceType);
    final docs=await analyticsDocuments(q,checkAccount:check);
    check();
    final rows=docs.map(CashbookEntry.fromSnapshot).where((r)=>sourceType==null||r.entry.sourceType==sourceType).toList();
    rows.sort((a,b){final c=(b.entry.createdAt?.millisecondsSinceEpoch??0).compareTo(a.entry.createdAt?.millisecondsSinceEpoch??0);return c==0?b.entry.id.compareTo(a.entry.id):c;});
    return rows;
  }
  Future<({CashbookEntry payment,FinanceBill bill})> salaryReceipt(String receiptId,{required String expectedBillId})async{
    final account=_uid;
    final doc=await _db.collection('finance_ledger').doc(receiptId).get(_server).timeout(const Duration(seconds:20));
    if(!doc.exists||_uid!=account)throw StateError('Recorded salary receipt is unavailable.');
    final payment=CashbookEntry.fromSnapshot(doc);
    if(payment.entry.sourceId!=expectedBillId)throw StateError('Receipt does not match the salary bill.');
    final bill=await salaryBill(payment);
    if(_uid!=account)throw StateError('School account changed.');
    return (payment:payment,bill:bill);
  }
  Future<FinanceBill> salaryBill(CashbookEntry row)async{
    final account=_uid,e=row.entry;
    if(e.sourceType!='salary'||e.direction!='debit'||e.sourceId.isEmpty)throw ArgumentError('Choose a salary payment.');
    final doc=await _db.collection('finance_salary_bills').doc(e.sourceId).get(_server).timeout(const Duration(seconds:20));
    if(_uid!=account||!doc.exists)throw StateError('Salary bill is not available.');
    final bill=FinanceBill.fromSnapshot(doc);
    if(bill.staffId!=row.staffId||bill.paidMinor<e.amountMinor)throw StateError('Salary payment and bill do not match.');
    return bill;
  }
  Future<StudentFinanceStatement> student(String id)async{
    final account=_uid;
    void check(){if(_uid!=account)throw StateError('School account changed.');}
    final doc=await _db.collection('students').doc(id).get(_server).timeout(const Duration(seconds:20));
    if(!doc.exists||doc.data()?['status']=='draft')throw StateError('Student record is unavailable.');
    final m=doc.data()!,classId=(m['classId']??'').toString();
    final c=classId.isEmpty?null:(await _db.collection('classes').doc(classId).get(_server).timeout(const Duration(seconds:20))).data();
    final label=c==null?classId:[c['name'],c['section']].whereType<String>().where((s)=>s.isNotEmpty).join(' – ');
    final rows=await analyticsDocuments(_db.collection('finance_fee_bills').where('studentId',isEqualTo:id),checkAccount:check);
    final wallet=await _db.collection('finance_student_advances').doc(id).get(_server).timeout(const Duration(seconds:20));
    final purchases=await analyticsDocuments(_db.collection('inventory_sales').where('customerId',isEqualTo:id),checkAccount:check);
    final purchaseDues=<List<String>>[];
    var inventoryDue=0;
    for(final doc in purchases){
      final m=doc.data();
      if(m['customerType']!='student'||m['customerId']!=id)continue;
      final total=m['totalMinor'],rawPaid=m['paidMinor'];
      // Pre-order legacy sales were paid at checkout; new deferred orders
      // require an explicit paid balance. Fail rather than certify uncertain dues.
      final paid=rawPaid??(m['orderId']==null&&m['paymentMethod'] is String&&m['paymentMethod']!='Unpaid'?total:null);
      if(total is! int||paid is! int||total<0||paid<0||paid>total)throw StateError('Invalid student purchase balance: '+doc.id);
      if(total==paid)continue;
      inventoryDue+=total-paid;
      final date=m['soldAt'];
      purchaseDues.add([date is Timestamp?ledgerDay(date.toDate()):'Not recorded',
        (m['department']??'Inventory').toString()+' / '+(m['itemName']??doc.id).toString(),
        financeMoney(total),financeMoney(paid),financeMoney(total-paid)]);
    }
    check();
    final bills=rows.map(FinanceBill.fromSnapshot).toList()..sort((a,b)=>a.month.compareTo(b.month));
    if(bills.any((b)=>b.amountMinor<0||b.paidMinor<0||b.paidMinor>b.amountMinor))throw StateError('Invalid fee balance; accounts review required.');
    return StudentFinanceStatement(StudentDocumentFolder.fromData(id,m,{classId:label}),bills,(wallet.data()?['balanceMinor'] as num?)?.toInt()??0,inventoryDue,purchaseDues:purchaseDues);
  }
}
class StudentFinanceStatement{
  const StudentFinanceStatement(this.student,this.bills,this.advance,this.materialDue,{this.purchaseDues=const []});
  final StudentDocumentFolder student;
  final List<FinanceBill> bills;
  final int advance,materialDue;
  final List<List<String>> purchaseDues;
  int get billed=>bills.fold(0,(n,b)=>n+b.amountMinor);
  int get paid=>bills.fold(0,(n,b)=>n+b.paidMinor);
  int get feeDue=>billed-paid;
  int get due=>feeDue+materialDue;
}

class FinancePrintData{
  const FinancePrintData({required this.title,required this.subtitle,this.intro='',this.metrics=const [],this.headers=const [],this.rows=const [],this.note='',this.landscape=false});
  final String title,subtitle,intro,note;
  final List<(String,String)> metrics;
  final List<String> headers;
  final List<List<String>> rows;
  final bool landscape;
}
FinancePrintData cashbookPrint(List<CashbookEntry> rows,String query,{Map<String,String> recorders=const {}}){
  final total=CashbookTotals.of(rows);
  return FinancePrintData(title:'Cashbook & transaction ledger',subtitle:query.trim().isEmpty?'All recorded finance ledger transactions':'Search: '+query,
    metrics:[('Credit / cash in',financeMoney(total.credit)),('Debit / cash out',financeMoney(total.debit)),('Net movement',financeMoney(total.net)),('Transactions','${rows.length}')],
    headers:['Date / posted month','Name / party','Type / category','Reference / method','Description','Credit','Debit'],
    rows:[for(final r in rows)[ledgerTime(r.entry.createdAt)+' / '+r.entry.postedMonth,
      [r.entry.displayName,r.entry.payerName,r.entry.recipientName].where((s)=>s.isNotEmpty).toSet().join(' / '),
      r.type+' / '+r.entry.category+' '+r.entry.subcategory+' '+r.expenseCategory,
      r.entry.id+' / '+r.entry.reference+' / '+r.entry.method,
      r.entry.description+' | Recorded by: '+(recorders[r.entry.createdBy]??'Unknown account')+' | Source: '+r.entry.sourceId+(r.billMonth.isEmpty?'':' | Bill: '+r.billMonth),
      r.entry.direction=='credit'?financeMoney(r.entry.amountMinor):'',
      r.entry.direction=='debit'?financeMoney(r.entry.amountMinor):'']],
    note:'Cash movement from finance_ledger only. Credit means cash in; debit means cash out. Advances received are included once; advance application is not another receipt. Net is movement, not cash-on-hand or bank balance. Separate inventory registers and unpaid obligations are not included.',landscape:true);
}
FinancePrintData annualPrint(List<CashbookEntry> rows,int year){
  final matched=rows.where((r)=>r.entry.postedMonth.startsWith('$year-')).toList();
  final total=CashbookTotals.of(matched);
  final byMonth=<List<String>>[];
  for(var m=1;m<=12;m++){
    final key=financeMonth(DateTime(year,m)),n=CashbookTotals.of(matched.where((r)=>r.entry.postedMonth==key));
    byMonth.add([financeMonthLabel(key),financeMoney(n.credit),financeMoney(n.debit),financeMoney(n.net)]);
  }
  return FinancePrintData(title:'Annual financial statement',subtitle:'Calendar year $year | Cash basis',
    metrics:[('Total cash receipts',financeMoney(total.credit)),('Total cash payments',financeMoney(total.debit)),('Net cash movement',financeMoney(total.net))],
    headers:['Month','Cash received','Cash paid','Net movement'],rows:byMonth,
    note:'Management statement of recorded school finance cash movements, not an audited balance sheet or profit and loss account. Includes fee advance deposits; excludes unpaid bills and separate inventory transactions. Current year is year-to-date.');
}
FinancePrintData studentFinancePrint(StudentFinanceStatement s,{required bool reminder}){
  final f=s.student;
  final bills=reminder?s.bills.where((b)=>b.remainingMinor>0).toList():s.bills;
  return FinancePrintData(title:reminder?'Outstanding fee reminder':'Student financial clearance statement',
    subtitle:f.name+' | '+f.registrationNo+' | '+f.classLabel,
    intro:reminder?'Dear '+(f.guardianName.isEmpty?'Parent / Guardian':f.guardianName)+',\n\nOur school records show the outstanding amounts detailed below. We kindly request that you arrange settlement or contact the school accounts office if you have already made a payment, need clarification or wish to discuss a payment arrangement. Thank you for your continued cooperation in supporting your child’s education.':'This statement summarizes the recorded fee obligations and inventory purchase dues for the student. It is prepared for accounts verification and authorized clearance review.',
    metrics:[('Fees billed',financeMoney(s.billed)),('Fees settled',financeMoney(s.paid)),('Outstanding fees',financeMoney(s.feeDue)),('Inventory purchase dues',financeMoney(s.materialDue)),('Total recorded dues',financeMoney(s.due)),('Unapplied advance',financeMoney(s.advance))],
    headers:['Billing month / date','Fee / purchase description','Billed','Settled','Outstanding'],
    rows:[for(final b in bills)[financeMonthLabel(b.month),b.title.isEmpty?b.category:b.title,financeMoney(b.amountMinor),financeMoney(b.paidMinor),financeMoney(b.remainingMinor)],...s.purchaseDues],
    note:reminder?'Advance is shown separately and is not automatically deducted. Please quote the admission number when contacting the accounts office. No new charge is created by this letter.':
      'Recorded dues: '+(s.due==0?'zero in the queried fee and inventory purchase records.':'outstanding balances remain.')+' Unapplied advance is separate. This statement does not certify no dues or cover obligations outside the queried registers. Accounts officer must verify all obligations before signing.');
}
FinancePrintData concessionPrint(Map<String,dynamic> row)=>FinancePrintData(title:'Fee concession approval letter',
  subtitle:'Reference: '+(row['id']??'').toString()+' | '+(row['studentName']??'').toString(),
  intro:'Dear Parent / Guardian,\n\nThe school administration has recorded approval of the fee concession described below for your child. Please contact the accounts office to confirm its application to the relevant fee bill. Thank you for your cooperation.',
  metrics:[('Admission no.',(row['admissionNo']??'').toString()),('Fee period',(row['month']??'').toString()),('Approved concession',financeMoney((row['amountMinor'] as num).toInt())),('Approval date',(row['date']??'').toString())],
  note:'Scope: '+(row['scope']??'').toString()+'\n'+(row['note']??'').toString()+'\nThis approval letter does not itself post a fee adjustment, credit or payment. The existing payable balance remains authoritative until the accounts office records an authorized adjustment.');

typedef _Assets=({ByteData regular,ByteData bold,ByteData arabic,ByteData icon});
abstract final class FinanceReportPdf{
  static const _navy=PdfColor.fromInt(0xff183853);
  static const _teal=PdfColor.fromInt(0xff207976);
  static const _pale=PdfColor.fromInt(0xffedf5f5);
  static Future<Uint8List> build(FinancePrintData data)async=>compute(_render,(data:data,a:await SchoolPrintAssets.standard()),debugLabel:'finance-report');
  static pw.Document _doc(_Assets a,String title)=>pw.Document(title:title,author:SchoolPrintIdentity.name,
    theme:pw.ThemeData.withFont(base:pw.Font.ttf(a.regular),bold:pw.Font.ttf(a.bold),fontFallback:[pw.Font.ttf(a.arabic)]));
  static pw.MemoryImage _logo(_Assets a)=>pw.MemoryImage(a.icon.buffer.asUint8List(a.icon.offsetInBytes,a.icon.lengthInBytes));
  static pw.Widget _text(String text,{double size=9,bool bold=false,PdfColor color=_navy})=>pw.Text(text,style:pw.TextStyle(fontSize:size,color:color,fontWeight:bold?pw.FontWeight.bold:pw.FontWeight.normal));
  static pw.Widget _header(pw.MemoryImage logo,String title)=>pw.Column(crossAxisAlignment:pw.CrossAxisAlignment.start,children:[
    pw.Container(height:4,color:_teal),pw.SizedBox(height:7),
    pw.Row(children:[pw.Image(logo,width:38,height:38),pw.SizedBox(width:8),pw.Expanded(child:pw.Column(crossAxisAlignment:pw.CrossAxisAlignment.start,children:[
      _text(SchoolPrintIdentity.name,size:15,bold:true),_text(SchoolPrintIdentity.address+' | '+SchoolPrintIdentity.phones,size:7.5),_text(SchoolPrintIdentity.email,size:7.5),
    ]))]),pw.Divider(color:_teal),_text(title,size:16,bold:true),pw.SizedBox(height:5),
  ]);
  static Future<Uint8List> _render(({FinancePrintData data,_Assets a}) x)async{
    final r=x.data,doc=_doc(x.a,x.data.title),logo=_logo(x.a);
    final generated=ledgerDay(DateTime.now());
    doc.addPage(pw.MultiPage(pageFormat:r.landscape?PdfPageFormat.a4.landscape:PdfPageFormat.a4,margin:const pw.EdgeInsets.all(27),maxPages:1000,
      header:(_)=>pw.Column(crossAxisAlignment:pw.CrossAxisAlignment.start,children:[_header(logo,r.title),_text(r.subtitle,size:10),_text('Prepared: '+generated+' PKT',size:8)]),
      footer:(c)=>pw.Row(mainAxisAlignment:pw.MainAxisAlignment.spaceBetween,children:[_text('Confidential | School accounts',size:8),_text('Page ${c.pageNumber} of ${c.pagesCount}',size:8)]),
      build:(_)=>[
        if(r.intro.isNotEmpty)...[pw.SizedBox(height:12),_text(r.intro,size:10)],
        pw.SizedBox(height:9),
        for(var i=0;i<r.metrics.length;i+=2)pw.Row(children:[
          for(final m in r.metrics.skip(i).take(2))pw.Expanded(child:pw.Container(margin:const pw.EdgeInsets.all(3),padding:const pw.EdgeInsets.all(8),color:_pale,
            child:pw.Column(crossAxisAlignment:pw.CrossAxisAlignment.start,children:[_text(m.$1,size:8),_text(m.$2,size:13,bold:true)]))),
          if(i+1==r.metrics.length)pw.Expanded(child:pw.SizedBox()),
        ]),
        if(r.headers.isNotEmpty&&r.rows.isNotEmpty)...[
          pw.SizedBox(height:10),pw.TableHelper.fromTextArray(headers:r.headers,data:r.rows,
            headerStyle:pw.TextStyle(fontWeight:pw.FontWeight.bold,color:PdfColors.white,fontSize:8),
            headerDecoration:const pw.BoxDecoration(color:_navy),cellStyle:const pw.TextStyle(fontSize:8),
            cellPadding:const pw.EdgeInsets.all(5),oddRowDecoration:const pw.BoxDecoration(color:PdfColors.grey100),
            border:pw.TableBorder.all(color:PdfColors.grey300,width:.4)),
        ],
        if(r.headers.isNotEmpty&&r.rows.isEmpty)_text('No matching records.',size:10),
        pw.SizedBox(height:12),_text(r.note,size:9),
        pw.SizedBox(height:30),pw.Row(mainAxisAlignment:pw.MainAxisAlignment.spaceBetween,children:[_text('Accounts officer: __________________'),_text('Principal / Owner: __________________')]),
      ]));
    return doc.save();
  }
  static Future<Uint8List> salary(CashbookEntry payment,FinanceBill bill,{bool twoPerPage=true,AppliedAuthorization authorization=const AppliedAuthorization()})async{
    final e=payment.entry;
    if(e.sourceType!='salary'||e.direction!='debit'||e.sourceId!=bill.id||e.amountMinor<=0||bill.paidMinor<e.amountMinor)throw ArgumentError('Invalid salary payment.');
    return compute(_salary,(payment:payment,bill:bill,a:await SchoolPrintAssets.standard(),twoPerPage:twoPerPage,authorization:authorization),debugLabel:'salary-slip');
  }
  static Future<Uint8List> _salary(({CashbookEntry payment,FinanceBill bill,_Assets a,bool twoPerPage,AppliedAuthorization authorization}) x)async{
    final e=x.payment.entry,b=x.bill,doc=_doc(x.a,'Salary payment slip'),logo=_logo(x.a);
    pw.Widget field(String label,String value)=>pw.Expanded(child:pw.Padding(padding:const pw.EdgeInsets.symmetric(horizontal:3,vertical:2),child:pw.Column(crossAxisAlignment:pw.CrossAxisAlignment.start,children:[
      _text(label,size:8),_text(value.isEmpty?'—':value,size:10,bold:true),
    ])));
    pw.Widget pair(String l,String v,String l2,String v2)=>pw.Row(crossAxisAlignment:pw.CrossAxisAlignment.start,children:[field(l,v),field(l2,v2)]);
    pw.Widget copy(String title)=>pw.Container(padding:const pw.EdgeInsets.all(9),decoration:pw.BoxDecoration(border:pw.Border.all(color:_navy,width:.7),borderRadius:pw.BorderRadius.circular(4)),child:pw.Column(crossAxisAlignment:pw.CrossAxisAlignment.stretch,children:[
      pw.Row(children:[pw.Image(logo,width:32,height:32),pw.SizedBox(width:7),pw.Expanded(child:pw.Column(crossAxisAlignment:pw.CrossAxisAlignment.start,children:[
        _text(SchoolPrintIdentity.name,size:14,bold:true),_text(SchoolPrintIdentity.address+' | '+SchoolPrintIdentity.phones,size:7),
        _text('SALARY PAYMENT SLIP | CONFIDENTIAL',size:10,bold:true),
      ])),_text(title,size:10,bold:true,color:_teal)]),
      pw.Divider(color:_teal,height:5),
      pair('Employee',e.displayName,'Employee reference',b.staffId),
      pair('Salary month',financeMonthLabel(b.month),'Paid on (PKT)',ledgerTime(e.createdAt)),
      pair('Transaction ID',e.id,'Method / reference',e.method+(e.reference.isEmpty?'':' / '+e.reference)),
      pw.Divider(color:PdfColors.grey300,height:4),
      pw.Row(children:[field('Basic salary',financeMoney(b.basicMinor)),field('Allowances',financeMoney(b.allowanceMinor)),field('Bonus',financeMoney(b.bonusMinor)),field('Total bill',financeMoney(b.amountMinor))]),
      pw.Container(color:_pale,padding:const pw.EdgeInsets.all(4),child:pw.Row(children:[
        field('Paid this receipt',financeMoney(e.amountMinor)),field('Total paid to date',financeMoney(b.paidMinor)),field('Remaining balance',financeMoney(b.remainingMinor)),
      ])),
      _text('Balances reflect the latest server-verified salary bill at preparation. This slip acknowledges only the recorded payment.',size:7),
      pw.SizedBox(height:6),
      pw.Row(children:[
        for(final label in ['Employee signature','Accounts / principal signature','School stamp'])
          pw.Expanded(child:pw.Container(height:62,margin:const pw.EdgeInsets.all(2),padding:const pw.EdgeInsets.all(4),
            decoration:pw.BoxDecoration(border:pw.Border.all(color:PdfColors.grey400,width:.5)),
            child:pw.Column(crossAxisAlignment:pw.CrossAxisAlignment.start,children:[
              _text(label,size:7),
              if(label=='Accounts / principal signature'&&x.authorization.signatureBytes!=null)...[
                pw.Image(pw.MemoryImage(x.authorization.signatureBytes!),width:100,height:26,fit:pw.BoxFit.contain),
                _text(x.authorization.signature?.label??'',size:7),
              ],
              if(label=='School stamp'&&x.authorization.badgeBytes!=null)...[
                pw.Image(pw.MemoryImage(x.authorization.badgeBytes!),width:42,height:32,fit:pw.BoxFit.contain),
                _text(x.authorization.badge?.name??'',size:7),
              ],
            ]))),
      ]),
    ]));
    if(x.twoPerPage){
      doc.addPage(pw.Page(pageFormat:PdfPageFormat.a4,margin:const pw.EdgeInsets.all(22),build:(_)=>pw.Column(children:[
        copy('OFFICE COPY'),pw.SizedBox(height:8),pw.Divider(color:PdfColors.grey400),pw.SizedBox(height:8),copy('STAFF COPY'),
      ])));
    }else{
      for(final title in ['OFFICE COPY','STAFF COPY'])doc.addPage(pw.Page(pageFormat:PdfPageFormat.a4,margin:const pw.EdgeInsets.all(22),build:(_)=>copy(title)));
    }
    return doc.save();
  }
}
