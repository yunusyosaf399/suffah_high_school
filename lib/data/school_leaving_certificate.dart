import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'finance_models.dart';
import 'search_report_repository.dart';
import 'student_documents_repository.dart';
import 'student_invoice_repository.dart';
import 'student_promotion_repository.dart';

const leavingTemplateAsset = 'assets/certificates/school_leaving_certificate.png';

class LeavingField {
  const LeavingField(this.key, this.label, this.x, this.y, this.width,
      {this.required = false});
  final String key, label;
  final double x, y, width;
  final bool required;
}

// Reference image coordinates, scaled to landscape A4.
const leavingFields = [
  LeavingField('certificateNo', 'Certificate number', 188, 333, 132, required: true),
  LeavingField('session', 'Academic session', 208, 349, 124),
  LeavingField('admissionNo', 'Admission number', 674, 333, 125, required: true),
  LeavingField('class', 'Class', 624, 349, 124),
  LeavingField('issued', 'Date of issue', 1095, 333, 124, required: true),
  LeavingField('roll', 'Roll number', 1065, 349, 123),
  LeavingField('name', 'Student name', 220, 436, 1087, required: true),
  LeavingField('parent', 'Son / daughter of', 237, 458, 1070),
  LeavingField('gender', 'Gender', 185, 479, 535),
  LeavingField('id', 'B-Form / CNIC number', 830, 479, 477),
  LeavingField('dob', 'Date of birth (figures)', 268, 501, 452),
  LeavingField('dobWords', 'Date of birth (in words)', 782, 501, 525),
  LeavingField('birthplace', 'Place of birth', 215, 522, 505),
  LeavingField('nationality', 'Nationality', 793, 522, 514),
  LeavingField('religion', 'Religion', 190, 544, 530),
  LeavingField('admitted', 'Date of admission', 829, 544, 478),
  LeavingField('firstClass', 'Class admitted', 223, 565, 497),
  LeavingField('lastClass', 'Last class studied', 827, 565, 480),
  LeavingField('section', 'Section', 186, 587, 335),
  LeavingField('bodyRoll', 'Roll number (body)', 576, 587, 334),
  LeavingField('bodySession', 'Academic session (body)', 1014, 587, 293),
  LeavingField('leaving', 'Date of leaving', 225, 608, 495, required: true),
  LeavingField('lastResult', 'Last exam / result', 831, 608, 476),
  LeavingField('promoted', 'Promoted to class', 240, 630, 480),
  LeavingField('conduct', 'Conduct & character', 842, 630, 465),
  LeavingField('attendance', 'Attendance', 207, 651, 513),
  LeavingField('reason', 'Reason for leaving', 833, 651, 474, required: true),
  LeavingField('dues', 'Fee / dues clearance', 252, 673, 468),
  LeavingField('library', 'Library clearance', 826, 673, 481),
  LeavingField('remarks', 'Remarks / academic performance', 320, 694, 987),
];

String leavingDate(DateTime date) => date.toIso8601String().substring(0, 10);
DateTime? parseLeavingDate(String value) {
  if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value)) return null;
  final d = DateTime.tryParse(value);
  return d != null && leavingDate(d) == value ? d : null;
}

String _numberWords(int n) {
  const small = ['zero','one','two','three','four','five','six','seven','eight','nine',
    'ten','eleven','twelve','thirteen','fourteen','fifteen','sixteen','seventeen','eighteen','nineteen'];
  const tens = ['', '', 'twenty','thirty','forty','fifty','sixty','seventy','eighty','ninety'];
  if (n < 20) return small[n];
  if (n < 100) return tens[n ~/ 10] + (n % 10 == 0 ? '' : '-' + small[n % 10]);
  final unit = n < 1000 ? 100 : 1000;
  return _numberWords(n ~/ unit) + (unit == 100 ? ' hundred' : ' thousand') +
      (n % unit == 0 ? '' : ' ' + _numberWords(n % unit));
}

String leavingBirthWords(String date) {
  final d = parseLeavingDate(date);
  if (d == null || d.year < 1) return '';
  const days = ['', 'First','Second','Third','Fourth','Fifth','Sixth','Seventh','Eighth',
    'Ninth','Tenth','Eleventh','Twelfth','Thirteenth','Fourteenth','Fifteenth',
    'Sixteenth','Seventeenth','Eighteenth','Nineteenth','Twentieth','Twenty-first',
    'Twenty-second','Twenty-third','Twenty-fourth','Twenty-fifth','Twenty-sixth',
    'Twenty-seventh','Twenty-eighth','Twenty-ninth','Thirtieth','Thirty-first'];
  const months = ['January','February','March','April','May','June','July','August',
    'September','October','November','December'];
  return days[d.day] + ' ' + months[d.month - 1] + ' ' + _numberWords(d.year);
}

typedef LeavingDraft = ({Map<String, String> values, List<String> warnings});

class LeavingCertificateRepository {
  LeavingCertificateRepository({FirebaseFirestore? db}) : _db = db ?? FirebaseFirestore.instance;
  final FirebaseFirestore _db;
  static const _server = GetOptions(source: Source.server);

  Future<LeavingDraft> load(StudentDocumentFolder folder, {required String role}) async {
    if (!canManageStudentDocuments(role)) throw StateError('Certificate access denied.');
    final snapshot = await _db.collection('students').doc(folder.id).get(_server)
        .timeout(const Duration(seconds: 20));
    final data = snapshot.data();
    if (data == null || data['status'] == 'draft' ||
        snapshot.metadata.isFromCache || snapshot.metadata.hasPendingWrites) {
      throw StateError('A verified saved student record is required.');
    }
    final warnings = <String>[];
    final details = StudentPromotionRepository.map(data['details']);
    final student = StudentPromotionRepository.map(details['student']);
    final academic = StudentPromotionRepository.map(details['academic']);
    final guardian = StudentPromotionRepository.map(details['guardian']);
    String s(Object? value) => (value ?? '').toString().trim();
    final classId = s(data['classId']);
    final now = DateTime.now().toUtc().add(const Duration(hours: 5));
    final values = <String,String>{
      'name': s(data['fullName']), 'admissionNo': s(data['admissionNo']),
      'roll': s(data['rollNo']), 'bodyRoll': s(data['rollNo']),
      'session': s(academic['academicYear']), 'bodySession': s(academic['academicYear']),
      'issued': leavingDate(now), 'dob': s(student['dateOfBirth']),
      'gender': s(student['gender']) == 'Not specified' ? '' : s(student['gender']),
      'nationality': s(student['nationality']), 'birthplace': s(student['placeOfBirth']),
      'religion': s(student['religion']), 'admitted': s(academic['admissionDate']),
      if (['B-Form', 'National ID'].contains(student['idType'])) 'id': s(student['idNumber']),
      if (['Father','Mother'].contains(guardian['relationship'])) 'parent': s(data['guardianName']),
    };
    values['dobWords'] = leavingBirthWords(values['dob']!);
    // Independent optional reads. Failure leaves a field editable, not fabricated.
    await Future.wait<void>([
      () async {
        if (classId.isEmpty) return;
        try {
          final c = (await _db.collection('classes').doc(classId).get(_server)
              .timeout(const Duration(seconds: 12))).data();
          if (c != null) {
            values['class'] = s(c['name']); values['lastClass'] = s(c['name']);
            values['section'] = s(c['section']);
          }
        } catch (_) { warnings.add('Class lookup unavailable. Enter verified class and section.'); }
      }(),
      () async {
        try {
          final history = await StudentPromotionRepository(db: _db).history(folder.id)
              .timeout(const Duration(seconds: 15));
          if (history.isNotEmpty) values['firstClass'] = s(history.last['fromClassName']);
        } catch (_) { warnings.add('Enrollment history unavailable. Check class admitted.'); }
      }(),
      () async {
        try {
          final invoice = StudentInvoiceRepository(firestore: _db);
          final bills = (await invoice.loadBills({folder.id})
              .timeout(const Duration(seconds: 20)))[folder.id] ?? [];
          final materials = (await invoice.loadMaterialDues({folder.id})
              .timeout(const Duration(seconds: 20)))[folder.id] ?? 0;
          final due = bills.fold<int>(0, (n, b) => n + (b.remainingMinor > 0 ? b.remainingMinor : 0)) + materials;
          values['dues'] = bills.isEmpty && materials == 0 ? '' :
              due > 0 ? financeMoney(due) + ' outstanding' : 'No recorded outstanding balance';
        } catch (_) { warnings.add('Fee balances unavailable. Verify dues manually.'); }
      }(),
      () async {
        try {
          final report = await SearchReportRepository(firestore: _db)
              .attendance(SearchReportPeriod(now.year, 0), folder.id, folder.name, owner: role == 'owner')
              .timeout(const Duration(seconds: 20));
          final rate = report.metrics['Attendance'];
          if (rate != null && rate != '—') values['attendance'] = now.year.toString() + ': $rate (recorded days)';
        } catch (_) { warnings.add('Attendance unavailable. Check the attendance report.'); }
      }(),
      () async {
        try {
          final report = await SearchReportRepository(firestore: _db)
              .studentResults(SearchReportPeriod(now.year, 0), folder.id, folder.name, owner: role == 'owner')
              .timeout(const Duration(seconds: 25));
          if (report.rows.isNotEmpty) {
            final row = report.rows.last;
            values['lastResult'] = row[1] + ' / ' + row[3] + ': ' + row[4] + '/' + row[5] + ' (' + row[0] + ')';
          }
        } catch (_) { warnings.add('Released exam records unavailable. Check results manually.'); }
      }(),
    ]);
    return (values: values, warnings: warnings);
  }
}

class LeavingCertificatePdf {
  static Future<Uint8List> build(Map<String,String> values, Uint8List background) async {
    final font = await rootBundle.load('assets/fonts/NotoSans-Regular.ttf');
    final arabic = await rootBundle.load('assets/fonts/NotoSansArabic-Regular.ttf');
    return compute(_renderLeaving, (
      values: Map<String,String>.of(values), background: background,
      font: Uint8List.fromList(font.buffer.asUint8List(font.offsetInBytes, font.lengthInBytes)),
      arabic: Uint8List.fromList(arabic.buffer.asUint8List(arabic.offsetInBytes, arabic.lengthInBytes)),
    ));
  }
}

typedef _LeavingJob = ({Map<String,String> values, Uint8List background, Uint8List font, Uint8List arabic});
Future<Uint8List> _renderLeaving(_LeavingJob job) async {
  final decoded = img.decodeImage(job.background);
  if (decoded == null || decoded.width < 700 || decoded.height < 500 ||
      (decoded.width / decoded.height - 1448 / 1024).abs() > .015) {
    throw StateError('Choose the original landscape School Leaving Certificate template.');
  }
  final background = pw.MemoryImage(Uint8List.fromList(img.encodePng(decoded)));
  final doc = pw.Document(theme: pw.ThemeData.withFont(
    base: pw.Font.ttf(ByteData.sublistView(job.font)),
    fontFallback: [pw.Font.ttf(ByteData.sublistView(job.arabic))],
  ));
  final page = PdfPageFormat.a4.landscape;
  final sx = page.width / 1448, sy = page.height / 1024;
  doc.addPage(pw.Page(pageFormat: page, margin: pw.EdgeInsets.zero,
    build: (_) => pw.Stack(children: [
      pw.Image(background, width: page.width, height: page.height, fit: pw.BoxFit.fill),
      for (final field in leavingFields)
        if ((job.values[field.key] ?? '').trim().isNotEmpty)
          pw.Positioned(
            left: (field.x + 3) * sx,
            top: (field.y - 17) * sy,
            child: pw.SizedBox(
              width: (field.width - 6) * sx,
              height: 15 * sy,
              child: pw.Align(
                alignment: pw.Alignment.centerLeft,
                child: pw.FittedBox(
                  fit: pw.BoxFit.scaleDown,
                  alignment: pw.Alignment.centerLeft,
                  child: pw.Text(
                    job.values[field.key]!.trim(),
                    maxLines: 1,
                    style: const pw.TextStyle(
                      fontSize: 8,
                      color: PdfColor.fromInt(0xff102b50),
                    ),
                  ),
                ),
              ),
            ),
          ),
    ])));
  return doc.save();
}
