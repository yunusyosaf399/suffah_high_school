import 'dart:typed_data';

import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:image/image.dart' as img;

import 'school_print_identity.dart';

enum AwardCertificateType {
  character('Character Certificate','Good Character','in recognition of commendable conduct and responsible behaviour'),
  sports('Sports Certificate','Sports Achievement','in recognition of achievement in'),
  award('Certificate of Award','Special Award','in recognition of achievement in'),
  first('Certificate of Achievement','First Position','for securing First Position in'),
  second('Certificate of Achievement','Second Position','for securing Second Position in'),
  third('Certificate of Achievement','Third Position','for securing Third Position in'),
  excellence('Certificate of Excellence','Academic Excellence','in recognition of excellence in'),
  participation('Certificate of Participation','Participation','for participating in'),
  appreciation('Certificate of Appreciation','Special Appreciation','in appreciation of contributions to');

  const AwardCertificateType(this.title,this.defaultAwardName,this.phrase);
  final String title,defaultAwardName,phrase;
  String get label=>switch(this){
    first=>'First Position',second=>'Second Position',third=>'Third Position',
    _=>title,
  };
}

class AwardCertificateTemplate {
  const AwardCertificateTemplate(this.id,this.name,this.aspect,this.portrait,this.ink,this.accent,this.x,this.width);
  final int id,ink,accent;
  final String name;
  final double aspect,x,width;
  final bool portrait;
  String get asset=>'assets/certificates/cert_template_'+id.toString()+'.jpg';
  PdfPageFormat get page=>portrait?PdfPageFormat.a4:PdfPageFormat.a4.landscape;
}

const awardCertificateTemplates=[
  AwardCertificateTemplate(1,'Pastel Geometry',2144/1152,false,0xff29334f,0xff79406a,.19,.70),
  AwardCertificateTemplate(2,'Cyan Ribbon',1376/1824,true,0xff132b37,0xff075a72,.205,.59),
  AwardCertificateTemplate(3,'Teal & Gold',1.5,false,0xff173e45,0xff155b62,.405,.53),
  AwardCertificateTemplate(4,'Royal Navy & Gold',1.5,false,0xfffcf6e5,0xffffdc7e,.10,.62),
  AwardCertificateTemplate(5,'Emerald & Gold',1.5,false,0xfffcf6e5,0xffffdc7e,.10,.62),
];

class AwardCertificateData {
  const AwardCertificateData({required this.type,required this.studentName,
    required this.className,required this.registrationNo,required this.awardName,
    required this.context,required this.date});
  final AwardCertificateType type;
  final String studentName,className,registrationNo,awardName,context,date;
  String get statement=>type==AwardCertificateType.character
    ? 'This is to certify that the above-named student has demonstrated commendable conduct and responsible behaviour'+(context.trim().isEmpty?'.':' during '+context.trim()+'.')
    : 'This certificate is presented '+type.phrase+' '+context.trim()+'.';
}

typedef _AwardJob=({int templateId,AwardCertificateData data,Uint8List background,
  Uint8List logo,ByteData regular,ByteData bold,ByteData arabic,ByteData display,ByteData script});

class AwardCertificatePdf {
  static Future<Uint8List> build(AwardCertificateTemplate template,AwardCertificateData data)async{
    if(data.studentName.trim().isEmpty||data.awardName.trim().isEmpty||
       (data.type!=AwardCertificateType.character&&data.context.trim().isEmpty)){
      throw ArgumentError('Complete the certificate details.');
    }
    // Load named assets and copy their exact byte ranges. Avoid positional
    // indexing and keep the isolate independent of the asset bundle.
    Future<Uint8List> load(String path) async {
      final asset = await rootBundle.load(path);
      if (asset.lengthInBytes == 0) {
        throw StateError('Empty certificate asset: $path');
      }
      return Uint8List.fromList(
        asset.buffer.asUint8List(asset.offsetInBytes, asset.lengthInBytes),
      );
    }
    final background = await load(template.asset);
    final logo = await load('assets/certificates/logo_2.png');
    final regular = await load('assets/fonts/NotoSans-Regular.ttf');
    final bold = await load('assets/fonts/NotoSans-Bold.ttf');
    final arabic = await load('assets/fonts/NotoSansArabic-Regular.ttf');
    final display = await load('assets/fonts/CinzelDecorative-Regular.ttf');
    final script = await load('assets/fonts/GreatVibes-Regular.ttf');
    final job = (
      templateId: template.id, data: data, background: background, logo: logo,
      regular: ByteData.sublistView(regular),
      bold: ByteData.sublistView(bold),
      arabic: ByteData.sublistView(arabic),
      display: ByteData.sublistView(display),
      script: ByteData.sublistView(script),
    );
    return compute(_render, job, debugLabel: 'award-certificate');
  }
  static Future<Uint8List> _render(_AwardJob j) async {
    try {
      return await _renderPage(j);
    } catch (error, stack) {
      // Preserve the actual PDF-library stack across the isolate boundary.
      // Avoid adding student details to error messages.
      throw StateError('Certificate PDF rendering failed (template ' +
          j.templateId.toString() + ', ' + error.runtimeType.toString() + ').\n$stack');
    }
  }
  static Future<Uint8List> _renderPage(_AwardJob j) async {
    final t=awardCertificateTemplates.singleWhere((t)=>t.id==j.templateId);
    final d=j.data, page=t.page;
    final decoded=img.decodeImage(j.background);
    if(decoded==null||decoded.width<600||decoded.height<400)throw StateError('Invalid certificate background.');
    final ratio=decoded.width/decoded.height;
    // Contain the complete original design on A4, without cutting off borders.
    final w=ratio>page.width/page.height?page.width:page.height*ratio;
    final h=w/ratio, left=(page.width-w)/2, top=(page.height-h)/2;
    final regular=pw.Font.ttf(j.regular),bold=pw.Font.ttf(j.bold),arabic=pw.Font.ttf(j.arabic);
    final display=pw.Font.ttf(j.display),script=pw.Font.ttf(j.script);
    final doc=pw.Document(theme:pw.ThemeData.withFont(base:regular,bold:bold,fontFallback:[arabic]));
    final ink=PdfColor.fromInt(t.ink),accent=PdfColor.fromInt(t.accent);
    final logo=pw.MemoryImage(j.logo), background=pw.MemoryImage(j.background);
    pw.Widget line(String text,double y,double height,double size,{pw.Font? font,PdfColor? color,double? x,double? width})=>
      pw.Positioned(left:left+(x??t.x)*w,top:top+y*h,child:pw.SizedBox(width:(width??t.width)*w,height:height*h,
        child:pw.FittedBox(fit:pw.BoxFit.scaleDown,child:pw.Text(text,maxLines:1,
          style:pw.TextStyle(font:font??regular,fontFallback:font==null||identical(font,regular)?[arabic]:[regular,arabic],fontSize:size,color:color??ink)))));
    pw.Widget paragraph(String text,double y,double height)=>
      pw.Positioned(left:left+t.x*w,top:top+y*h,child:pw.SizedBox(width:t.width*w,height:height*h,
        child:pw.Center(child:pw.Text(text,textAlign:pw.TextAlign.center,maxLines:4,
          style:pw.TextStyle(font:regular,fontSize:t.portrait?11:13,color:ink,lineSpacing:3)))));
    pw.Widget crest(double x,double y,double size)=>pw.Positioned(left:left+x*w-size/2,top:top+y*h,
      child:pw.Image(logo,width:size,height:size,fit:pw.BoxFit.contain));
    pw.Widget sign(double y,double x,double width,String label)=>pw.Positioned(left:left+x*w,top:top+y*h,
      child:pw.SizedBox(width:width*w,height:.055*h,child:pw.Column(children:[
        pw.Container(height:.7,color:ink),pw.SizedBox(height:4),
        pw.FittedBox(fit:pw.BoxFit.scaleDown,child:pw.Text(label,style:pw.TextStyle(font:regular,color:ink,fontSize:10))),
      ])));
    final center=t.x+t.width/2;
    final portrait=t.portrait;
    final detail=[if(d.className.isNotEmpty)'Class: '+d.className,
      if(d.registrationNo.isNotEmpty)'Admission No.: '+d.registrationNo].join('   |   ');
    final titleFont=t.id==1||t.id==2?script:display;
    final awardFont=t.id==3?display:script;
    doc.addPage(pw.Page(pageFormat:page,margin:pw.EdgeInsets.zero,build:(_)=>pw.Stack(children:[
      pw.Positioned(left:left,top:top,child:pw.Image(background,width:w,height:h,fit:pw.BoxFit.fill)),
      // Portrait artwork has a fixed central cyan seal. Use the existing seal
      // as the crest mount and keep the heading above, recipient below.
      if(portrait)...[
        crest(.495,.405,49),
        line(SchoolPrintIdentity.name,.245,.033,17,font:bold),
        line(SchoolPrintIdentity.address,.278,.022,10),
        line(d.type.title,.310,.052,28,font:titleFont,color:accent),
        line('Proudly presented to',.365,.025,11),
        line(d.studentName,.518,.058,35,font:script,color:accent),
        if(detail.isNotEmpty) line(detail,.578,.025,10),
        line(d.awardName,.615,.050,26,font:awardFont,color:accent),
        paragraph(d.statement,.670,.085),
        line('Date of issue: '+d.date,.770,.025,10),
        sign(.819,t.x+.015,.25,'Class Teacher / Coordinator'),
        sign(.819,t.x+t.width-.265,.25,'Principal'),
      ]else...[
        crest(center,.125,47),
        line(SchoolPrintIdentity.name,.225,.043,23,font:bold),
        line(SchoolPrintIdentity.address,.269,.027,11),
        line(d.type.title,.307,.077,38,font:titleFont,color:accent),
        line('Proudly presented to',.392,.032,13),
        line(d.studentName,.431,.093,46,font:script,color:accent),
        if(detail.isNotEmpty) line(detail,.526,.035,11),
        line(d.awardName,.572,.078,32,font:awardFont,color:accent),
        paragraph(d.statement,.653,.103),
        line('Date of issue: '+d.date,.768,.031,11),
        sign(.833,t.x+.025,t.width*.38,'Class Teacher / Coordinator'),
        sign(.833,t.x+t.width*.595,t.width*.38,'Principal'),
      ],
      // Rank is explicit in the body and, on the two gold-medal templates,
      // in the clear central medal area. Other artwork is left unmodified.
      if((t.id==4||t.id==5)&&[AwardCertificateType.first,AwardCertificateType.second,AwardCertificateType.third].contains(d.type))
        line(d.type==AwardCertificateType.first?'1st':d.type==AwardCertificateType.second?'2nd':'3rd',
          t.id == 4 ? 0.345 : 0.322, 0.071, 27,font:display,color:const PdfColor.fromInt(0xff59400c),x:.785,width:.10),
    ])));
    return doc.save();
  }
}
