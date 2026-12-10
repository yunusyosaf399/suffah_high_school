import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart' show compute;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'examination_repository.dart';
import 'grade_policy.dart';
import 'school_print_assets.dart';
import 'school_print_identity.dart';

enum ExamDocumentKind { marks, attendance, slips }

typedef ExamData = Map<String, dynamic>;
String examDocText(Object? value) => (value ?? '').toString().trim();

class ExamDocumentPaper {
  const ExamDocumentPaper(this.id, this.data);
  final String id;
  final ExamData data;
  String get session => examDocText(data['cycleId'] ?? data['sessionId'] ?? id);
  String get classId => examDocText(data['classId']);
  String get className => examDocText(data['className'] ?? classId);
  String get title => examDocText(data['sessionTitle'] ?? data['title'] ?? 'Examination');
  String get subject => examDocText(data['subject']);
  String get date => examDocText(data['examDate']);
  String get type => examDocText(data['paperType']);
  String get status => examDocText(data['resultStatus'] ?? 'draft');
  bool get published => data['active'] == true || status == 'released';
  bool get locked => data['cycleId'] is String && session.isNotEmpty;
  num get maximum {
    final n = data['maxMarks'];
    if (n is! num || !n.isFinite || n <= 0) throw StateError('Invalid maximum marks for $subject.');
    return n;
  }
}

class ExamDocumentStudent {
  const ExamDocumentStudent(this.id, this.name, this.roll, this.guardian);
  final String id, name, roll, guardian;
}

List<ExamDocumentStudent> examDocumentRoster(ExamDocumentPaper paper, Map<String, dynamic> raw) {
  final ids = paper.locked ? examStrings(paper.data['expectedStudentIds']) : raw.keys.toList();
  if (ids.isEmpty || ids.length > 1000 || ids.toSet().length != ids.length ||
      (paper.locked && (raw.length != ids.length || !raw.keys.toSet().containsAll(ids)))) {
    throw StateError('Missing or inconsistent examination roster. Check the scheduled paper.');
  }
  final students = [
    for (final id in ids)
      ExamDocumentStudent(id, examDocText(gradeMap(raw[id])['fullName']),
        examDocText(gradeMap(raw[id])['rollNo']), examDocText(gradeMap(raw[id])['guardianName'])),
  ];
  if (students.any((s) => s.name.isEmpty)) throw StateError('A student name is missing from the roster.');
  students.sort((a,b) {
    final an = int.tryParse(a.roll), bn = int.tryParse(b.roll);
    final order = an != null && bn != null ? an.compareTo(bn) : a.roll.compareTo(b.roll);
    return order != 0 ? order : a.name.compareTo(b.name);
  });
  return students;
}

const examPrintDefaultPolicy = GradePolicy(name: 'Default paper grading scale',
  weights: defaultGradeWeights, thresholds: defaultGradeThresholds);

String examDocNumber(num value) => value == value.roundToDouble() ? value.toInt().toString() : value.toStringAsFixed(2);
String examDocPercent(num score, num total) => (score / total * 100).toStringAsFixed(2) + '%';

class ExamMarksRow {
  const ExamMarksRow(this.student, this.score, this.total, this.policy, this.remark);
  final ExamDocumentStudent student;
  final num? score;
  final num total;
  final GradePolicy policy;
  final String remark;
  String get percentage => score == null ? '' : examDocPercent(score!, total);
  String get grade => score == null ? '' : policy.grade(score! / total * 100);
  String get remarks => remark.isNotEmpty ? remark : score == null ? 'Not recorded' : grade == 'F' ? 'Below pass threshold' : 'Recorded';
}

class ExamDocumentSelection {
  const ExamDocumentSelection({required this.papers, required this.students,
    required this.policy, this.usesDefaultPolicy = false, this.marks = const []});
  final List<ExamDocumentPaper> papers;
  final List<ExamDocumentStudent> students;
  final GradePolicy policy;
  final bool usesDefaultPolicy;
  final List<ExamMarksRow> marks;
}

class ExamDocumentsRepository {
  ExamDocumentsRepository({FirebaseFirestore? db}) : _db = db ?? FirebaseFirestore.instance;
  final FirebaseFirestore _db;
  static const _server = GetOptions(source: Source.server);

  Future<List<QueryDocumentSnapshot<ExamData>>> _all(Query<ExamData> query, {required int cap}) async {
    final out = <QueryDocumentSnapshot<ExamData>>[];
    final ordered = query.orderBy(FieldPath.documentId);
    while (true) {
      final page = await (out.isEmpty ? ordered : ordered.startAfterDocument(out.last))
          .limit(250).get(_server).timeout(const Duration(seconds: 30));
      if (page.metadata.isFromCache || page.metadata.hasPendingWrites) {
        throw StateError('School records are not server verified. Reconnect and refresh.');
      }
      out.addAll(page.docs);
      if (out.length > cap) throw StateError('Too many records. Narrow the examination selection.');
      if (page.docs.length < 250) return out;
    }
  }

  Future<List<ExamDocumentPaper>> papers(String role) async {
    if (!canManageExamCentre(role)) throw StateError('Examination access denied.');
    final docs = await _all(_db.collection('examinations'), cap: 5000);
    return docs.map((d) => ExamDocumentPaper(d.id, d.data()))
        .where((p) => p.classId.isNotEmpty && p.subject.isNotEmpty)
        .toList()..sort((a,b) => b.date.compareTo(a.date));
  }

  Future<ExamDocumentSelection> load({required String role, required ExamDocumentKind kind,
      required ExamDocumentPaper selected}) async {
    if (!canManageExamCentre(role)) throw StateError('Examination access denied.');
    final ref = _db.collection('examinations').doc(selected.id);
    final fresh = await ref.get(_server).timeout(const Duration(seconds: 20));
    if (!fresh.exists || fresh.metadata.isFromCache || fresh.metadata.hasPendingWrites) {
      throw StateError('Paper is no longer available. Refresh.');
    }
    final paper = ExamDocumentPaper(fresh.id, fresh.data()!);
    if (paper.classId != selected.classId || paper.session != selected.session) {
      throw StateError('Paper changed. Refresh.');
    }
    final papers = <ExamDocumentPaper>[paper];
    if (kind == ExamDocumentKind.slips) {
      if (!paper.published) throw StateError('Choose a published examination.');
      final docs = await _all(_db.collection('examinations').where('classId', isEqualTo: paper.classId), cap: 5000);
      papers
        ..clear()
        ..addAll(docs.map((d) => ExamDocumentPaper(d.id, d.data()))
          .where((p) => p.session == paper.session && p.published))
        ..sort((a,b) {
          final date = a.date.compareTo(b.date);
          return date != 0 ? date : a.subject.compareTo(b.subject);
        });
      if (papers.isEmpty || papers.length > 24) {
        throw StateError('A roll number slip supports 1–24 scheduled papers. Review the selected examination.');
      }
      if (paper.locked) {
        final cycle = await _db.collection('exam_term_cycles').doc(paper.session).get(_server)
            .timeout(const Duration(seconds: 20));
        if (!cycle.exists || cycle.metadata.isFromCache || cycle.metadata.hasPendingWrites) {
          throw StateError('Cannot verify the examination calendar.');
        }
        final data = cycle.data()!;
        final expected = examStrings(data['paperIds']).toSet();
        final excluded = gradeMap(data['excludedDates']);
        if (papers.any((p) => !expected.contains(p.id) || excluded.containsKey(p.date))) {
          throw StateError('Resolve the pending school closure or schedule change before printing slips.');
        }
      }
    }
    final raw = paper.locked ? gradeMap(paper.data['rosterSnapshot']) :
      <String,dynamic>{for(final d in await _all(_db.collection('class_rosters').doc(paper.classId)
        .collection('students').where('active',isEqualTo:true), cap:1000)) d.id:d.data()};
    final roster = examDocumentRoster(paper, raw);
    if (kind == ExamDocumentKind.slips) {
      if (roster.any((s) => s.roll.isEmpty) || roster.map((s) => s.roll).toSet().length != roster.length) {
        throw StateError('Missing or duplicate roll numbers. Correct the roster before printing slips.');
      }
      if (paper.locked) {
        for (final p in papers) {
          if (!p.locked) throw StateError('Examination roster is inconsistent.');
          final other = examDocumentRoster(p, gradeMap(p.data['rosterSnapshot']));
          final identities = {for (final s in other) s.id: (s.name, s.roll)};
          if (other.length != roster.length || roster.any((s) => identities[s.id] != (s.name, s.roll))) {
            throw StateError('Paper rosters differ. Review the examination before printing slips.');
          }
        }
      }
    }
    var policy = examPrintDefaultPolicy;
    var defaultPolicy = true;
    final rows = <ExamMarksRow>[];
    if (kind == ExamDocumentKind.marks) {
      final assignment = await _db.collection('grade_class_policies').doc(paper.classId)
          .get(_server).timeout(const Duration(seconds: 20));
      if (assignment.metadata.isFromCache || assignment.metadata.hasPendingWrites) {
        throw StateError('Cannot verify the assigned grade policy.');
      }
      if (assignment.exists) {
        policy = GradePolicy.fromData(gradeMap(assignment.data()!['policy']));
        defaultPolicy = false;
      }
      final marks = await _all(ref.collection('marks'), cap: 2000);
      final saved = {for (final mark in marks) mark.id: mark.data()};
      // Never discard historic marks or silently replace missing scores with zero.
      final ids = roster.map((s) => s.id).toSet();
      if (saved.keys.any((id) => !ids.contains(id))) {
        throw StateError('Recorded marks exist outside the available roster. Review this paper before printing.');
      }
      final maximum = paper.maximum;
      for (final student in roster) {
        final mark = saved[student.id];
        final score = mark?['score'];
        if (mark != null && (score is! num || !score.isFinite || score < 0 || score > maximum)) {
          throw StateError('Invalid saved marks for ' + student.name + '. Correct them before printing.');
        }
        rows.add(ExamMarksRow(student, score as num?, maximum, policy, examDocText(mark?['remarks'])));
      }
    }
    return ExamDocumentSelection(papers: papers, students: roster, policy: policy,
      usesDefaultPolicy: defaultPolicy, marks: rows);
  }
}

typedef _ExamPrintAssets = ({ByteData regular, ByteData bold, ByteData arabic, ByteData icon});

class ExamDocumentPdf {
  static Future<Uint8List> build(ExamDocumentKind kind, ExamDocumentSelection selection,
      {Set<String>? studentIds, bool blankMarks = false}) async {
    final selected = studentIds == null ? selection.students :
      selection.students.where((s) => studentIds.contains(s.id)).toList();
    if (selected.isEmpty) throw StateError('Select at least one student.');
    if (kind == ExamDocumentKind.slips && selected.length > 200) {
      throw StateError('Select up to 200 students per PDF.');
    }
    return compute(_renderExamDocuments, (kind:kind, selection:selection, students:selected,
      blankMarks:blankMarks, assets:await SchoolPrintAssets.standard()), debugLabel:'exam-documents');
  }
}

typedef _ExamPrintJob = ({ExamDocumentKind kind, ExamDocumentSelection selection,
  List<ExamDocumentStudent> students, bool blankMarks, _ExamPrintAssets assets});
const _navy = PdfColor.fromInt(0xff183c70);
const _gold = PdfColor.fromInt(0xffb49b55);
pw.Text _t(String s, {double size=9, bool bold=false, PdfColor color=PdfColors.black}) =>
  pw.Text(s,style:pw.TextStyle(fontSize:size,color:color,fontWeight:bold?pw.FontWeight.bold:pw.FontWeight.normal));
pw.Widget _schoolHeader(pw.MemoryImage logo, String title, String subtitle, {bool compact=false}) => pw.Row(children:[
  pw.Image(logo,width:compact?33:48,height:compact?33:48),
  pw.SizedBox(width:8),
  pw.Expanded(child:pw.Column(crossAxisAlignment:pw.CrossAxisAlignment.start,children:[
    _t(SchoolPrintIdentity.name,size:compact?14:19,bold:true,color:_navy),
    _t(SchoolPrintIdentity.address + ' | ' + SchoolPrintIdentity.phones,size:compact?7:8),
    _t(title,size:compact?11:14,bold:true,color:_navy),
    _t(subtitle,size:compact?8:9),
  ])),
]);
pw.Widget _signatures(List<String> labels) => pw.Row(mainAxisAlignment:pw.MainAxisAlignment.spaceBetween,children:[
  for(final label in labels) pw.Column(children:[
    pw.SizedBox(width:112,height:13),
    pw.Container(width:112,height:.6,color:_navy),
    _t(label,size:7),
  ]),
]);
pw.Widget _table(List<String> headers,List<List<String>> rows,{double size=9,double pad=4}) =>
  pw.TableHelper.fromTextArray(headers:headers,data:rows,
    headerDecoration:const pw.BoxDecoration(color:_navy),
    headerStyle:pw.TextStyle(color:PdfColors.white,fontSize:size,fontWeight:pw.FontWeight.bold),
    cellStyle:pw.TextStyle(fontSize:size),
    cellPadding:pw.EdgeInsets.symmetric(horizontal:3,vertical:pad),
    oddRowDecoration:const pw.BoxDecoration(color:PdfColors.grey100),
    border:pw.TableBorder.all(color:PdfColors.grey400,width:.45));

String _paperLabel(ExamDocumentPaper p) => [p.subject,p.type].where((v)=>v.isNotEmpty).join(' / ');
String _rosterLabel(ExamDocumentPaper p) => p.locked?'Locked examination roster':'Current class roster (legacy paper; verify membership)';

Future<Uint8List> _renderExamDocuments(_ExamPrintJob job) async {
  final s=job.selection, p=s.papers.first;
  final a=job.assets;
  final doc=pw.Document(theme:pw.ThemeData.withFont(base:pw.Font.ttf(a.regular),
    bold:pw.Font.ttf(a.bold),fontFallback:[pw.Font.ttf(a.arabic)]));
  final logo=pw.MemoryImage(a.icon.buffer.asUint8List(a.icon.offsetInBytes,a.icon.lengthInBytes));
  if(job.kind==ExamDocumentKind.slips){
    final format=PdfPageFormat.a4;
    final width=format.width-40, height=(format.height-40-14)/2;
    for(var i=0;i<job.students.length;i+=2){
      doc.addPage(pw.Page(pageFormat:format,margin:const pw.EdgeInsets.all(20),build:(_)=>pw.Column(children:[
        _slip(logo,s,job.students[i],width,height),
        pw.SizedBox(height:14,child:pw.Center(child:pw.Divider(color:PdfColors.grey500,thickness:.5))),
        if(i+1<job.students.length)_slip(logo,s,job.students[i+1],width,height),
      ])));
    }
  }else{
    final marks=job.kind==ExamDocumentKind.marks;
    final byId={for(final row in s.marks)row.student.id:row};
    final headers=marks?['No.','Roll No.','Student name','Class','Subject','Obtained','Total','Weightage (%)','Grade','Remarks']:
      ['No.','Roll No.','Student name','Class','Subject','Present','Absent','Student signature','Remarks'];
    final rows=<List<String>>[
      for(var i=0;i<job.students.length;i++)
        if(marks) [
          (i+1).toString(),job.students[i].roll,job.students[i].name,p.className,p.subject,
          job.blankMarks||byId[job.students[i].id]?.score==null?'':examDocNumber(byId[job.students[i].id]!.score!),
          examDocNumber(p.maximum),
          job.blankMarks?'':byId[job.students[i].id]?.percentage??'',
          job.blankMarks?'':byId[job.students[i].id]?.grade??'',
          job.blankMarks?'':byId[job.students[i].id]?.remarks??'',
        ]else[(i+1).toString(),job.students[i].roll,job.students[i].name,p.className,p.subject,'','','',''],
    ];
    doc.addPage(pw.MultiPage(pageFormat:PdfPageFormat.a4.landscape,
      margin:const pw.EdgeInsets.all(24),maxPages:100,
      header:(_)=>pw.Column(crossAxisAlignment:pw.CrossAxisAlignment.start,children:[
        _schoolHeader(logo,marks?'Examination Marks Sheet':'Examination Attendance Sheet',p.title+' | '+p.className),
        pw.Divider(color:_gold),
        _t(_paperLabel(p)+' | '+p.date+' | '+examTiming(p)+' (PKT) | Candidates: '+job.students.length.toString(),bold:true),
        _t(_rosterLabel(p)+' | Results: '+p.status,size:8),
        if(marks)_t(job.blankMarks?'Blank marks register — complete after assessment.':
          'Weightage (%) = obtained / total × 100. Paper grade based on '+s.policy.name+
          (s.usesDefaultPolicy?' (no class policy assigned).': ' (current class policy).')+' Not a cumulative DMC grade.',size:8),
        pw.SizedBox(height:8),
      ]),
      footer:(c)=>pw.Align(alignment:pw.Alignment.centerRight,child:_t('Page '+c.pageNumber.toString()+' of '+c.pagesCount.toString(),size:8)),
      build:(_)=>[
        _table(headers,rows,size:8,pad:marks?4:8),
        pw.SizedBox(height:12),
        if(!marks)_t('Total present: __________     Total absent: __________     Total candidates: '+job.students.length.toString(),bold:true),
        if(marks&&!job.blankMarks)_t('Recorded: '+job.students.where((st)=>byId[st.id]?.score!=null).length.toString()+
          ' / '+job.students.length.toString()+' | Blank marks are not zero.',size:9),
        pw.SizedBox(height:14),
        _signatures(marks?['Subject teacher','Checked by','Examination in-charge']:['Invigilator','Checked by','Examination in-charge']),
      ]));
  }
  return doc.save();
}

pw.Widget _slip(pw.MemoryImage logo,ExamDocumentSelection s,ExamDocumentStudent student,double width,double height){
  final p=s.papers.first;
  final compact=s.papers.length>12;
  return pw.Container(width:width,height:height,padding:const pw.EdgeInsets.all(10),
    decoration:pw.BoxDecoration(border:pw.Border.all(color:_navy,width:1.2)),
    child:pw.Column(crossAxisAlignment:pw.CrossAxisAlignment.stretch,children:[
      _schoolHeader(logo,'EXAMINATION ROLL NUMBER SLIP',p.title,compact:true),
      pw.Divider(color:_gold, height:7),
      pw.Row(children:[
        pw.Expanded(child:pw.Column(crossAxisAlignment:pw.CrossAxisAlignment.start,children:[
          pw.SizedBox(height:17,child:pw.FittedBox(fit:pw.BoxFit.scaleDown,alignment:pw.Alignment.centerLeft,
            child:_t('Student: '+student.name,size:12,bold:true))),
          pw.SizedBox(height:12,child:pw.FittedBox(fit:pw.BoxFit.scaleDown,alignment:pw.Alignment.centerLeft,
            child:_t('Guardian: '+student.guardian,size:9))),
          _t('Class: '+p.className,size:9),
        ])),
        pw.Container(padding:const pw.EdgeInsets.symmetric(horizontal:12,vertical:4),
          decoration:const pw.BoxDecoration(color:_navy),
          child:pw.Column(children:[_t('ROLL NO.',size:8,color:PdfColors.white),
            _t(student.roll,size:18,bold:true,color:PdfColors.white)])),
      ]),
      pw.SizedBox(height:5),
      // One fixed-height schedule region per slip; long text scales inside
      // its row rather than spilling onto the second student's slip.
      pw.Expanded(child:pw.FittedBox(fit:pw.BoxFit.scaleDown,alignment:pw.Alignment.topLeft,
        child:pw.SizedBox(width:width-22,child:_table(
          ['Date','Subject / paper','Time (PKT)','Marks'],
          [for(final paper in s.papers)[paper.date,_paperLabel(paper),examTiming(paper),examDocNumber(paper.maximum)]],
          size:compact?7.5:9,pad:compact?1:3)))),
      pw.SizedBox(height:4),
      _t('Bring this slip to each paper. Arrive before the scheduled start. Follow invigilator instructions and check the latest school notice for changes.',size:7),
      if(!p.locked)_t('Legacy paper: current roster; verify eligibility with the examination office.',size:7),
      pw.SizedBox(height:4),
      _signatures(['Student signature','Examination in-charge']),
    ]));
}
