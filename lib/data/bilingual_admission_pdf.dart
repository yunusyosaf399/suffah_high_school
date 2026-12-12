import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'school_print_assets.dart';
import 'school_print_identity.dart';

typedef AdmissionPrintSection=({String title,List<({String label,String value})> fields});

/// All labels are paired with Urdu; do not silently substitute English.
const admissionUrduLabels=<String,String>{
  'Student identity':'طالب علم کی ذاتی معلومات',
  'Full name':'پورا نام',
  'Admission / registration no.':'داخلہ / رجسٹریشن نمبر',
  'Roll number':'رول نمبر',
  'Class & section':'جماعت اور سیکشن',
  'Date of birth':'تاریخ پیدائش',
  'Gender':'جنس',
  'Parent / guardian':'والدین / سرپرست',
  'Guardian name':'سرپرست کا نام',
  'Relationship':'رشتہ',
  'Primary phone':'بنیادی فون نمبر',
  'Emergency phone':'ہنگامی رابطہ نمبر',
  'Guardian email':'سرپرست کا ای میل',
  'Occupation':'پیشہ',
  'Contact & residence':'رابطہ اور رہائش',
  'Street / house':'گلی / مکان',
  'Area / neighborhood':'علاقہ / محلہ',
  'City':'شہر',
  'Postal code':'پوسٹل کوڈ',
  'Country':'ملک',
  'Student phone':'طالب علم کا فون',
  'Student email':'طالب علم کا ای میل',
  'Nationality':'قومیت',
  'Academic placement':'تعلیمی معلومات',
  'Academic year':'تعلیمی سال',
  'Term':'تعلیمی مدت',
  'Campus':'کیمپس',
  'Admission date':'تاریخ داخلہ',
  'Previous school':'سابقہ اسکول',
  'Previous grade':'سابقہ جماعت',
  'Office use / document checklist':'دفتری استعمال / دستاویزات کی جانچ',
  'Birth certificate / identity checked':'پیدائش / شناختی دستاویز کی تصدیق',
  'Previous school record checked':'سابقہ اسکول کے ریکارڈ کی تصدیق',
  'Admission decision':'داخلے کا فیصلہ',
  'Review date':'تاریخ جانچ',
};
String admissionUrduLabel(String label)=>admissionUrduLabels[label]??(throw StateError('Missing Urdu admission label: '+label));

/// Proposed wording for the school to approve; no fees, penalties or legal
/// waivers are invented. The pairs intentionally have the same meaning.
const admissionTerms=<({String english,String urdu})>[
  (english:'Admission is subject to verification of the application, required documents, class placement and school approval.',
    urdu:'داخلہ درخواست، مطلوبہ دستاویزات اور جماعت کے تعین کی تصدیق اور اسکول کی منظوری سے مشروط ہے۔'),
  (english:'The student should attend school regularly and arrive on time. The guardian should inform the school of absences and request leave through the approved procedure.',
    urdu:'طالب علم باقاعدگی سے اسکول آئے اور وقت کی پابندی کرے۔ غیر حاضری کی صورت میں سرپرست اسکول کو اطلاع دے اور مقررہ طریقے سے چھٹی کی درخواست دے۔'),
  (english:'School uniform, cleanliness and the published school rules should be observed. Students must treat staff and other students with respect.',
    urdu:'اسکول کی وردی، صفائی اور جاری کردہ قواعد کی پابندی کی جائے۔ طلبہ اساتذہ، عملے اور دوسرے طلبہ کے ساتھ احترام سے پیش آئیں۔'),
  (english:'Students should complete assigned work and take part in assessments. Guardians should cooperate with teachers and attend scheduled meetings when possible.',
    urdu:'طلبہ تفویض کردہ کام مکمل کریں اور امتحانات میں حصہ لیں۔ سرپرست اساتذہ سے تعاون کریں اور ممکن ہو تو مقررہ ملاقاتوں میں شرکت کریں۔'),
  (english:'Fees and other approved charges are payable according to the fee schedule communicated by the school. Any concession or payment arrangement requires school approval.',
    urdu:'فیس اور دیگر منظور شدہ واجبات اسکول کی جانب سے بتائے گئے شیڈول کے مطابق ادا کیے جائیں۔ رعایت یا ادائیگی کے کسی انتظام کے لیے اسکول کی منظوری ضروری ہے۔'),
  (english:'Students should care for school books, equipment and property. Loss or damage should be reported to the school office.',
    urdu:'طلبہ اسکول کی کتابوں، سامان اور املاک کی حفاظت کریں۔ کسی نقصان یا گمشدگی کی اطلاع اسکول کے دفتر کو دیں۔'),
  (english:'Guardians should keep contact and emergency information up to date and inform the school of relevant health or support needs.',
    urdu:'سرپرست رابطے اور ہنگامی معلومات تازہ رکھیں اور صحت یا اضافی معاونت کی متعلقہ ضروریات سے اسکول کو آگاہ کریں۔'),
  (english:'The guardian should follow the school’s authorized arrival, collection and safety procedures. Changes to authorized collection arrangements should be reported.',
    urdu:'سرپرست اسکول آنے، بچے کو لے جانے اور حفاظت کے منظور شدہ طریقوں کی پابندی کریں۔ بچے کو لے جانے کے مجاز انتظام میں تبدیلی کی اطلاع دیں۔'),
  (english:'Transfer, withdrawal and school leaving documents are handled through the school’s published procedures. The guardian should contact the office for the applicable requirements.',
    urdu:'منتقلی، اسکول چھوڑنے اور متعلقہ دستاویزات کا عمل اسکول کے جاری کردہ طریقہ کار کے مطابق ہوگا۔ متعلقہ شرائط کے لیے سرپرست دفتر سے رابطہ کریں۔'),
];
const admissionDeclaration=(english:'I confirm that the information supplied is accurate to the best of my knowledge. I have read and understood the school-approved admission conditions and will cooperate with the school.',
  urdu:'میں تصدیق کرتا / کرتی ہوں کہ فراہم کردہ معلومات میرے علم کے مطابق درست ہیں۔ میں نے اسکول کی منظور شدہ شرائط داخلہ پڑھ اور سمجھ لی ہیں اور اسکول سے تعاون کروں گا / گی۔');

class _UrduBlock {
  const _UrduBlock(this.image,this.width,this.height);
  final pw.MemoryImage image;
  final double width,height;
  pw.Widget widget()=>pw.Align(alignment:pw.Alignment.centerRight,child:pw.Image(image,width:width,height:height));
}
/// Use Flutter's paragraph engine as in the exam-paper generator, because
/// Nastaliq requires contextual glyph shaping. Only Urdu runs become images.
abstract final class BilingualAdmissionPdf {
  static const _navy=PdfColor.fromInt(0xff183853);
  static const _teal=PdfColor.fromInt(0xff207976);
  static const _pale=PdfColor.fromInt(0xffedf5f5);
  static const _family='AdmissionNastaliqPdf';
  static Future<void>? _fontLoad;
  static Future<void> _ensureFont()async{
    final pending=_fontLoad??=_loadFont();
    try{await pending;}catch(_){if(identical(_fontLoad,pending))_fontLoad=null;rethrow;}
  }
  static Future<void> _loadFont()async{
    final loader=FontLoader(_family);
    loader.addFont(SchoolPrintAssets.load('assets/fonts/NotoNastaliqUrdu-Regular.ttf'));
    loader.addFont(SchoolPrintAssets.load('assets/fonts/NotoNastaliqUrdu-Bold.ttf'));
    await loader.load();
  }
  static Future<_UrduBlock> _urdu(String text,{required double width,double size=10,bool bold=false})async{
    final builder=ui.ParagraphBuilder(ui.ParagraphStyle(
      textDirection:ui.TextDirection.rtl,textAlign:ui.TextAlign.right,
      fontFamily:_family,fontSize:size,height:1.75,locale:const ui.Locale('ur','PK')));
    builder.pushStyle(ui.TextStyle(fontFamily:_family,fontSize:size,
      color:const ui.Color(0xff183853),locale:const ui.Locale('ur','PK'),
      fontWeight:bold?ui.FontWeight.w700:ui.FontWeight.w400));
    builder.addText(text);builder.pop();
    final paragraph=builder.build()..layout(ui.ParagraphConstraints(width:width));
    final height=paragraph.height+4;
    if(height>400){paragraph.dispose();throw const FormatException('Admission text is too long to print safely.');}
    const scale=4.0;
    final recorder=ui.PictureRecorder();
    final canvas=ui.Canvas(recorder)..scale(scale);
    canvas.drawParagraph(paragraph,const ui.Offset(0,1));
    final picture=recorder.endRecording();
    ui.Image? image;
    try{
      image=await picture.toImage((width*scale).ceil(),(height*scale).ceil());
      final bytes=await image.toByteData(format:ui.ImageByteFormat.png);
      if(bytes==null)throw StateError('Urdu rendering failed.');
      return _UrduBlock(pw.MemoryImage(bytes.buffer.asUint8List(bytes.offsetInBytes,bytes.lengthInBytes)),width,height);
    }finally{image?.dispose();picture.dispose();paragraph.dispose();}
  }
  static pw.Widget _english(String value,{double size=9,bool bold=false,PdfColor color=_navy})=>pw.Text(value,
    textDirection:pw.TextDirection.ltr,textAlign:pw.TextAlign.left,
    style:pw.TextStyle(fontSize:size,color:color,fontWeight:bold?pw.FontWeight.bold:pw.FontWeight.normal));
  static Future<pw.Widget> _heading(String english,String urdu)async{
    final right=await _urdu(urdu,width:240,size:11,bold:true);
    return pw.Container(margin:const pw.EdgeInsets.only(top:5,bottom:3),padding:const pw.EdgeInsets.symmetric(horizontal:6,vertical:2),
      color:_pale,child:pw.Row(crossAxisAlignment:pw.CrossAxisAlignment.center,children:[
        pw.Expanded(child:_english(english,size:10,bold:true)),right.widget(),
      ]));
  }
  static Future<pw.Widget> _field(String label,String value)async{
    final right=await _urdu(admissionUrduLabel(label),width:142,size:9.5);
    final rtl=RegExp(r'[\u0600-\u06ff\u0750-\u077f\u08a0-\u08ff]').hasMatch(value);
    final answer=rtl?(await _urdu(value,width:230,size:10)).widget():_english(value,size:9);
    return pw.Container(padding:const pw.EdgeInsets.symmetric(vertical:1),decoration:const pw.BoxDecoration(
      border:pw.Border(bottom:pw.BorderSide(color:PdfColors.grey300,width:.45))),
      child:pw.Row(crossAxisAlignment:pw.CrossAxisAlignment.center,children:[
        pw.SizedBox(width:130,child:_english(label,size:8.5)),
        pw.Expanded(child:pw.Container(margin:const pw.EdgeInsets.symmetric(horizontal:6),padding:const pw.EdgeInsets.symmetric(horizontal:4,vertical:2),
          constraints:const pw.BoxConstraints(minHeight:17),
          decoration:const pw.BoxDecoration(border:pw.Border(bottom:pw.BorderSide(color:PdfColors.grey500,width:.45))),
          child:answer)),
        right.widget(),
      ]));
  }
  static Future<pw.Widget> _parallel(String english,String urdu,{bool bold=false})async{
    final right=await _urdu(urdu,width:252,size:10.5,bold:bold);
    return pw.Container(padding:const pw.EdgeInsets.symmetric(vertical:3),decoration:const pw.BoxDecoration(
      border:pw.Border(bottom:pw.BorderSide(color:PdfColors.grey300,width:.45))),
      child:pw.Row(crossAxisAlignment:pw.CrossAxisAlignment.start,children:[
        pw.Expanded(child:_english(english,size:8.5,bold:bold)),
        pw.SizedBox(width:12),right.widget(),
      ]));
  }
  /// Separate manual-only employment agreement; no staff data is loaded.
  static Future<Uint8List> buildEmploymentContract()async{
    await _ensureFont();
    final a=await SchoolPrintAssets.standard();
    final doc=pw.Document(title:'Employment contract',author:SchoolPrintIdentity.name,
      theme:pw.ThemeData.withFont(base:pw.Font.ttf(a.regular),bold:pw.Font.ttf(a.bold),fontFallback:[pw.Font.ttf(a.arabic)]));
    final logo=pw.MemoryImage(a.icon.buffer.asUint8List(a.icon.offsetInBytes,a.icon.lengthInBytes));
    final title=await _urdu('معاہدہ ملازمت',width:200,size:16,bold:true);
    final fields=<({String en,String ur})>[
      (en:'Employee name',ur:'ملازم کا نام'),(en:'Father / guardian name',ur:'والد / سرپرست کا نام'),
      (en:'Employee / identity reference',ur:'ملازم / شناختی حوالہ'),(en:'Address and contact',ur:'پتہ اور رابطہ'),
      (en:'Designation and department',ur:'عہدہ اور شعبہ'),(en:'Employment type',ur:'ملازمت کی نوعیت'),
      (en:'Start date',ur:'تاریخ آغاز'),(en:'End date / ongoing status',ur:'تاریخ اختتام / جاری ملازمت'),
      (en:'Basic salary (PKR)',ur:'بنیادی تنخواہ (روپے)'),(en:'Allowances / benefits',ur:'الاؤنس اور مراعات'),
      (en:'Pay date / frequency',ur:'ادائیگی کی تاریخ / مدت'),(en:'Working hours / days',ur:'اوقات اور ایام کار'),
      (en:'Place of work',ur:'جائے کار'),(en:'Probation / review period',ur:'آزمائشی مدت / جائزہ'),
      (en:'Leave entitlement',ur:'چھٹی کا استحقاق'),(en:'Notice period',ur:'اطلاع کی مدت'),
      (en:'Reporting officer',ur:'نگران افسر'),(en:'Contract reference / date',ur:'معاہدے کا حوالہ / تاریخ'),
    ];
    final identity=<pw.Widget>[
      await _heading('Employment particulars','ملازمت کی تفصیلات'),
      await _parallel('Manual form. Complete all agreed particulars before either party signs.','دستی فارم۔ دونوں فریق دستخط کرنے سے پہلے تمام متفقہ تفصیلات مکمل کریں۔',bold:true),
      for(final f in fields)await _parallel(f.en+' ____________________',f.ur+' ____________________'),
      await _heading('Additional agreed terms / attachments','اضافی متفقہ شرائط / منسلکات'),
      for(var i=0;i<4;i++)pw.Container(height:21,decoration:const pw.BoxDecoration(border:pw.Border(bottom:pw.BorderSide(color:PdfColors.grey400,width:.5)))),
    ];
    final terms=<({String en,String ur})>[
      (en:'Appointment and duties. The employee shall perform the agreed duties of the stated post with due care and professional conduct. Additional duties shall be reasonable and consistent with the agreed role.',ur:'تقرری اور فرائض۔ ملازم مقررہ عہدے کے متفقہ فرائض ذمہ داری اور پیشہ ورانہ رویے سے انجام دے گا۔ اضافی فرائض معقول اور متفقہ عہدے کے مطابق ہوں گے۔'),
      (en:'Attendance and working time. Observe the agreed work schedule, record attendance accurately, notify the school of absence and follow the authorized leave procedure.',ur:'حاضری اور اوقات کار۔ متفقہ اوقات کی پابندی، درست حاضری کا اندراج، غیر حاضری کی اطلاع اور منظور شدہ طریقے سے چھٹی کی درخواست ضروری ہے۔'),
      (en:'Pay and benefits. The school shall pay agreed remuneration and benefits on the agreed schedule. Deductions, if any, must be authorized and lawful; no amount is implied by this template.',ur:'تنخواہ اور مراعات۔ اسکول متفقہ شیڈول کے مطابق تنخواہ اور مراعات ادا کرے گا۔ کوئی بھی کٹوتی مجاز اور قانون کے مطابق ہو؛ اس فارم سے کوئی رقم مقرر نہیں ہوتی۔'),
      (en:'Probation and performance. Any probation, review and confirmation arrangements shall be recorded in the particulars above. Performance feedback shall be communicated fairly.',ur:'آزمائشی مدت اور کارکردگی۔ آزمائشی مدت، جائزہ اور توثیق کی شرائط اوپر درج ہوں گی۔ کارکردگی سے متعلق رائے منصفانہ طریقے سے دی جائے گی۔'),
      (en:'Leave and holidays. Entitlements and holidays follow the agreed terms, applicable law and approved school policy. Emergency absence should be reported as soon as reasonably possible.',ur:'چھٹی اور تعطیلات۔ چھٹی کا استحقاق متفقہ شرائط، قابل اطلاق قانون اور منظور شدہ اسکول پالیسی کے مطابق ہوگا۔ ہنگامی غیر حاضری کی اطلاع جلد از جلد دی جائے۔'),
      (en:'Professional conduct. Treat students, parents and colleagues respectfully; avoid harassment, discrimination, bullying and conflicts of interest. Observe approved safeguarding procedures.',ur:'پیشہ ورانہ رویہ۔ طلبہ، والدین اور ساتھیوں کے ساتھ احترام سے پیش آئیں۔ ہراسانی، امتیاز، دھونس اور مفادات کے ٹکراؤ سے بچیں۔ بچوں کے تحفظ کے منظور شدہ طریقوں کی پابندی کریں۔'),
      (en:'Teaching and assigned work. Where applicable, plan lessons, maintain accurate records, assess students fairly and protect examination integrity. Non-teaching staff shall maintain the records and duties relevant to their role.',ur:'تدریس اور تفویض کردہ کام۔ جہاں اطلاق ہو، سبق کی منصوبہ بندی، درست ریکارڈ، منصفانہ جائزہ اور امتحانی دیانت داری یقینی بنائیں۔ غیر تدریسی عملہ اپنے عہدے سے متعلق ریکارڈ اور فرائض برقرار رکھے۔'),
      (en:'Confidentiality and data protection. Use school records only for authorized duties; protect student and staff information, passwords and examination materials. Report suspected loss or unauthorized access.',ur:'رازداری اور معلومات کا تحفظ۔ اسکول کا ریکارڈ صرف مجاز فرائض کے لیے استعمال کریں؛ طلبہ و عملے کی معلومات، پاس ورڈ اور امتحانی مواد محفوظ رکھیں۔ نقصان یا غیر مجاز رسائی کی اطلاع دیں۔'),
      (en:'School property and safety. Use school equipment responsibly, follow safety instructions and report hazards, damage or incidents promptly.',ur:'اسکول کی املاک اور حفاظت۔ سامان ذمہ داری سے استعمال کریں، حفاظتی ہدایات پر عمل کریں اور خطرے، نقصان یا واقعے کی بروقت اطلاع دیں۔'),
      (en:'Discipline and grievances. Concerns shall be addressed through the approved school procedure, with a fair opportunity to respond. Nothing here removes lawful employee rights.',ur:'نظم و ضبط اور شکایات۔ مسائل منظور شدہ اسکول طریقہ کار کے مطابق حل کیے جائیں اور جواب دینے کا منصفانہ موقع دیا جائے۔ یہ معاہدہ قانونی حقوق ختم نہیں کرتا۔'),
      (en:'Changes and termination. Changes to agreed terms should be documented and accepted by both parties. Notice, resignation and termination must follow agreed lawful terms and applicable procedures.',ur:'تبدیلی اور اختتام۔ متفقہ شرائط میں تبدیلی تحریری طور پر دونوں فریق قبول کریں۔ اطلاع، استعفیٰ اور ملازمت کا اختتام متفقہ قانونی شرائط اور متعلقہ طریقہ کار کے مطابق ہوگا۔'),
      (en:'Handover. On departure, return school property, authorized records and access credentials through the school office. Final settlement shall be handled according to the agreed terms and applicable law.',ur:'حوالگی۔ ملازمت ختم ہونے پر اسکول کی املاک، مجاز ریکارڈ اور رسائی کی اسناد دفتر کے ذریعے واپس کریں۔ آخری حساب متفقہ شرائط اور قابل اطلاق قانون کے مطابق ہوگا۔'),
      (en:'Agreement and governing requirements. The signed particulars and approved attachments form the agreement, subject to applicable law. Both parties should retain a signed copy and resolve ambiguities before signing.',ur:'معاہدہ اور قانونی تقاضے۔ دستخط شدہ تفصیلات اور منظور شدہ منسلکات قابل اطلاق قانون کے تابع معاہدہ تشکیل دیتے ہیں۔ دونوں فریق دستخط شدہ نقل رکھیں اور دستخط سے پہلے ابہام دور کریں۔'),
    ];
    final agreement=<pw.Widget>[
      await _heading('Terms and conditions','شرائط و ضوابط'),
      await _parallel('Proposed wording for management and legal review before use.','استعمال سے پہلے انتظامی اور قانونی جائزے کے لیے مجوزہ عبارت۔',bold:true),
      for(var i=0;i<terms.length;i++)await _parallel('${i+1}. ${terms[i].en}','${terms[i].ur} (${i+1})'),
      await _heading('Acceptance and signatures','قبولیت اور دستخط'),
      await _parallel('Both parties confirm they have read and understood the completed agreement and received a copy.','دونوں فریق تصدیق کرتے ہیں کہ انہوں نے مکمل معاہدہ پڑھ اور سمجھ لیا ہے اور ایک نقل حاصل کی ہے۔'),
      pw.SizedBox(height:14),
      await _parallel('Employee signature: __________________','ملازم کے دستخط: __________________'),
      await _parallel('School representative: __________________','اسکول کے نمائندے کے دستخط: __________________'),
      await _parallel('Witness / date: __________________','گواہ / تاریخ: __________________'),
      await _parallel('School stamp: __________________','اسکول کی مہر: __________________'),
    ];
    for(final content in [identity,agreement])doc.addPage(pw.MultiPage(pageFormat:PdfPageFormat.a4,margin:const pw.EdgeInsets.all(24),maxPages:15,
      header:(_)=>pw.Column(children:[
        pw.Container(height:3,color:_teal),pw.SizedBox(height:6),
        pw.Row(children:[pw.Image(logo,width:38,height:38),pw.SizedBox(width:8),pw.Expanded(child:pw.Column(crossAxisAlignment:pw.CrossAxisAlignment.start,children:[
          _english(SchoolPrintIdentity.name,size:15,bold:true),_english(SchoolPrintIdentity.address+' | '+SchoolPrintIdentity.phones,size:7.5),
        ]))]),pw.Divider(color:_teal),
        pw.Row(children:[pw.Expanded(child:_english('Employment contract',size:16,bold:true)),title.widget()]),
      ]),
      footer:(c)=>pw.Row(mainAxisAlignment:pw.MainAxisAlignment.spaceBetween,children:[
        _english('Manual contract | Confidential',size:8),_english('Page ${c.pageNumber} of ${c.pagesCount}',size:8),
      ]),build:(_)=>content));
    return doc.save();
  }
  static Future<Uint8List> build({required List<AdmissionPrintSection> sections,required bool blank,String generated=''})async{
    await _ensureFont();
    final assets=await SchoolPrintAssets.standard();
    final doc=pw.Document(title:'Bilingual admission form',author:SchoolPrintIdentity.name,
      theme:pw.ThemeData.withFont(base:pw.Font.ttf(assets.regular),bold:pw.Font.ttf(assets.bold),fontFallback:[pw.Font.ttf(assets.arabic)]));
    final logo=pw.MemoryImage(assets.icon.buffer.asUint8List(assets.icon.offsetInBytes,assets.icon.lengthInBytes));
    final title=await _urdu('درخواست برائے داخلہ',width:200,size:16,bold:true);
    final school=await _urdu('دی صفہ ہائی اسکول، سخرا، سوات',width:220,size:11,bold:true);
    final mode=await _urdu(blank?'خالی فارم — ہاتھ سے پُر کریں':'درج شدہ معلومات — دستخط سے پہلے تصدیق کریں',width:240,size:9.5);
    final pageOne=<pw.Widget>[
      await _parallel('Complete each field once in the shared writing space. Office assigns registration and roll numbers.',
        'ہر خانے میں ایک بار معلومات درج کریں۔ رجسٹریشن اور رول نمبر اسکول کا دفتر جاری کرے گا۔'),
    ];
    final office=<pw.Widget>[];
    for(final section in sections){
      final target=section.title=='Office use / document checklist'?office:pageOne;
      target.add(await _heading(section.title,admissionUrduLabel(section.title)));
      for(final f in section.fields){target.add(await _field(f.label,blank?'':f.value));}
    }
    final terms=<pw.Widget>[
      await _heading('Admission terms & conditions','داخلے کی شرائط و ضوابط'),
      await _parallel('Proposed school terms — management must approve the wording before official use.',
        'مجوزہ اسکول شرائط — سرکاری استعمال سے پہلے انتظامیہ ان کی منظوری دے۔',bold:true),
      for(var i=0;i<admissionTerms.length;i++)await _parallel(
        '${i+1}. ${admissionTerms[i].english}','${admissionTerms[i].urdu}  (${i+1})'),
      await _heading('Parent / guardian declaration','والدین / سرپرست کا اقرار نامہ'),
      await _parallel(admissionDeclaration.english,admissionDeclaration.urdu),
      ...office,
      pw.SizedBox(height:12),
      await _parallel('Parent / guardian signature: __________________','والدین / سرپرست کے دستخط: __________________'),
      await _parallel('Admissions officer / principal: __________________','داخلہ افسر / پرنسپل کے دستخط: __________________'),
      await _parallel('Date: ______________   School stamp: ______________','تاریخ: ______________   اسکول کی مہر: ______________'),
    ];
    pw.Widget header(pw.Context context)=>pw.Column(crossAxisAlignment:pw.CrossAxisAlignment.stretch,children:[
      pw.Container(height:3,color:_teal),pw.SizedBox(height:5),
      pw.Row(crossAxisAlignment:pw.CrossAxisAlignment.center,children:[
        pw.Image(logo,width:38,height:38),pw.SizedBox(width:7),
        pw.Expanded(child:pw.Column(crossAxisAlignment:pw.CrossAxisAlignment.start,children:[
          _english(SchoolPrintIdentity.name,size:15,bold:true),
          _english(SchoolPrintIdentity.address+' | '+SchoolPrintIdentity.phones,size:7.5),
          _english(SchoolPrintIdentity.email,size:7.5),
        ])),school.widget(),
      ]),
      pw.Divider(color:_teal,height:7),
      pw.Row(children:[pw.Expanded(child:_english('Admission form',size:17,bold:true)),title.widget()]),
      pw.Row(children:[pw.Expanded(child:_english(blank?'BLANK FORM | Complete by hand':'PRE-FILLED | Review before signing',size:8,color:_teal)),mode.widget()]),
    ]);
    pw.Widget footer(pw.Context c)=>pw.Column(children:[
      pw.Divider(color:PdfColors.grey300,height:5),
      pw.Row(mainAxisAlignment:pw.MainAxisAlignment.spaceBetween,children:[
        _english(blank?'School office form':'Confidential - school use',size:7.5),
        if(generated.isNotEmpty)_english('Prepared: '+generated+' PKT',size:7),
        _english('Page ${c.pageNumber} of ${c.pagesCount}',size:7.5),
      ]),
    ]);
    // Start the agreement on a new sheet. Multipage layout allows long saved
    // values or terms to wrap rather than shrink below legible print size.
    for(final content in [pageOne,terms]){
      doc.addPage(pw.MultiPage(pageFormat:PdfPageFormat.a4,margin:const pw.EdgeInsets.all(24),
        maxPages:12,header:header,footer:footer,build:(_)=>content));
    }
    return doc.save();
  }
}
