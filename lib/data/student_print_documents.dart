import 'dart:typed_data';
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'finance_models.dart';
import 'student_documents_repository.dart';
import 'student_invoice_repository.dart';

const _school = 'Suffah High School';
const _navy = PdfColor.fromInt(0xff193354);
const _muted = PdfColor.fromInt(0xff536478);
const _pale = PdfColor.fromInt(0xffeef3f8);
const _rule = PdfColor.fromInt(0xffc8d3df);

class StudentPrintDocuments {
  static Future<pw.MemoryImage> _logo() async {
    final d = await rootBundle.load('assets/icon/app_icon.png');
    return pw.MemoryImage(d.buffer.asUint8List(d.offsetInBytes, d.lengthInBytes));
  }
  static String _date(DateTime d) => d.toIso8601String().substring(0, 10);
  static String _money(int n) => financeMoney(n).replaceFirst('Rs ', '');
  static pw.Widget _text(String s, {double size = 9, bool bold = false,
      PdfColor color = _navy, int? maxLines}) => pw.Text(s, maxLines: maxLines,
        style: pw.TextStyle(fontSize: size, color: color,
          fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal));
  static pw.Widget _header(pw.MemoryImage logo, String title, {double size = 16}) =>
      pw.Row(children: [
        pw.Image(logo, width: 38, height: 38),
        pw.SizedBox(width: 8),
        pw.Expanded(child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [_text(_school, size: size, bold: true),
            _text(title, size: 9, color: _muted, bold: true)])),
      ]);
  static pw.Widget _line(String label, String value) => pw.Padding(
    padding: const pw.EdgeInsets.symmetric(vertical: 2),
    child: pw.Row(children: [
      pw.Expanded(child: _text(label, color: _muted)),
      pw.SizedBox(width: 5), _text(value, bold: true),
    ]));
  static pw.Widget _identity(StudentDocumentFolder s) => pw.Column(
    crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
      _text(s.name, size: 13, bold: true, maxLines: 2),
      _text('Admission: ' + s.registrationNo + ' | Class: ' + s.classLabel, maxLines: 2),
      _text('Guardian: ' + s.guardianName, maxLines: 2),
      _text('Roll: ' + s.rollNo + ' | DOB: ' + s.dateOfBirth, maxLines: 2),
      if (s.campus.isNotEmpty) _text('Campus: ' + s.campus, maxLines: 1),
    ]);
  static pw.Widget _total(StudentFeeInvoice i) => pw.Container(
    color: _navy, padding: const pw.EdgeInsets.all(8),
    child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
      _text('TOTAL AMOUNT DUE', color: PdfColors.white, bold: true),
      _text(financeMoney(i.totalDue), color: PdfColors.white, size: 16, bold: true),
    ]));
  static pw.Widget _summary(StudentFeeInvoice i) => pw.Column(
    crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
      _line('Earlier tuition balance', _money(i.overdueTuition)),
      _line('Current tuition balance', _money(i.tuitionDue - i.overdueTuition)),
      _line('Earlier transport balance', _money(i.overdueTransport)),
      _line('Current transport balance', _money(i.transportDue - i.overdueTransport)),
      _line('Selected other fees', _money(i.otherDue)),
      _line('Stationery / materials', _money(i.materialDue)),
      pw.SizedBox(height: 6), _total(i),
    ]);
  static pw.Widget _table(List<List<String>> rows) {
    pw.TableRow row(List<String> cells, bool head, int index) => pw.TableRow(
      decoration: pw.BoxDecoration(color: head ? _navy : (index.isEven ? _pale : PdfColors.white)),
      children: [for (var c = 0; c < cells.length; c++)
        pw.Container(padding: const pw.EdgeInsets.symmetric(horizontal: 3, vertical: 4),
          alignment: c == 0 ? pw.Alignment.centerLeft : pw.Alignment.centerRight,
          child: _text(cells[c], size: 8, maxLines: 2,
            color: head ? PdfColors.white : _navy, bold: head || c == 2 || c == 4 || c == 5))]);
    return pw.Table(columnWidths: const {
      0: pw.FlexColumnWidth(1.8), 1: pw.FlexColumnWidth(1),
      2: pw.FlexColumnWidth(1), 3: pw.FlexColumnWidth(1),
      4: pw.FlexColumnWidth(1), 5: pw.FlexColumnWidth(1),
    }, border: pw.TableBorder.all(color: _rule, width: .4), children: [
      row(['Month / charge', 'Tuition paid', 'Tuition due', 'Transport paid', 'Transport due', 'Other due'], true, 0),
      for (var index = 0; index < rows.length; index++) row(rows[index], false, index),
    ]);
  }
  static Future<Uint8List> invoices(List<StudentDocumentFolder> students,
      Map<String, StudentFeeInvoice> invoices, DateTime issued) async {
    final logo = await _logo();
    final doc = pw.Document();
    for (final student in students) {
      final invoice = invoices[student.id]!;
      final ref = student.registrationNo + '-' + invoice.throughMonth;
      final rows = <List<String>>[
        for (final m in invoice.months) [
          financeMonthLabel(m.month),
          m.hasTuition ? _money(m.tuitionPaid) : '-',
          m.hasTuition ? _money(m.tuitionDue) : '-',
          m.hasTransport ? _money(m.transportPaid) : '-',
          m.hasTransport ? _money(m.transportDue) : '-', '-',
        ],
        for (final e in invoice.otherFees.entries) [e.key, '-', '-', '-', '-', _money(e.value)],
        if (invoice.materialDue > 0) ['Stationery / materials', '-', '-', '-', '-', _money(invoice.materialDue)],
      ];
      const perPage = 12;
      final pages = (rows.length + perPage - 1) ~/ perPage;
      for (var p = 0; p < pages; p++) {
        final number = (p + 1).toString() + '/' + pages.toString();
        final part = rows.skip(p * perPage).take(perPage).toList();
        doc.addPage(pw.Page(pageFormat: PdfPageFormat.a4.landscape,
          margin: const pw.EdgeInsets.all(24),
          build: (_) => pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
            pw.Expanded(flex: 7, child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
                _header(logo, 'FEE INVOICE / STUDENT COPY'),
                pw.SizedBox(height: 8),
                pw.Container(color: _pale, padding: const pw.EdgeInsets.all(8),
                  child: pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
                    pw.Expanded(flex: 3, child: _identity(student)),
                    pw.SizedBox(width: 8),
                    pw.Expanded(flex: 2, child: pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
                        _text('Ref: $ref', bold: true, maxLines: 2),
                        _text('Issued: ' + _date(issued)),
                        _text('Through: ' + financeMonthLabel(invoice.throughMonth)),
                        _text('Page $number | PKR', color: _muted),
                      ])),
                  ])),
                pw.SizedBox(height: 8), _table(part), pw.SizedBox(height: 8),
                pw.Row(children: [
                  pw.Expanded(child: _text('Earlier dues are included in the total. A dash means no generated charge. This is not a receipt.', size: 8, color: _muted)),
                  pw.SizedBox(width: 8), _total(invoice),
                ]),
                pw.Spacer(),
                _text('Cashier use: Amount received __________  Balance __________  Signature __________', size: 8),
              ])),
            pw.SizedBox(width: 12), pw.Container(width: 1, color: _rule), pw.SizedBox(width: 12),
            pw.Expanded(flex: 3, child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
                _header(logo, 'OFFICE COPY', size: 12),
                pw.SizedBox(height: 10), _identity(student), pw.SizedBox(height: 8),
                _text('Ref: $ref', maxLines: 2),
                _text('Issued: ' + _date(issued) + ' | Page $number'),
                pw.Divider(color: _rule), _summary(invoice), pw.SizedBox(height: 10),
                _text('Full invoice total, not a page subtotal.', size: 8, color: _muted),
                pw.Spacer(),
                _text('Amount received: __________________'),
                pw.SizedBox(height: 15), _text('Balance: _________________________'),
                pw.SizedBox(height: 15), _text('Signature: ________________________'),
                pw.SizedBox(height: 8), _text('Not a receipt until payment is recorded.', size: 8, color: _muted),
              ])),
          ])));
      }
    }
    return doc.save();
  }
  static Future<Uint8List> idCard(StudentDocumentFolder student, {Uint8List? photo}) async {
    final logo = await _logo();
    final doc = pw.Document();
    doc.addPage(pw.Page(
      pageFormat: const PdfPageFormat(85.6 * PdfPageFormat.mm, 54 * PdfPageFormat.mm),
      margin: const pw.EdgeInsets.all(8),
      build: (_) => pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
        _header(logo, 'STUDENT ID CARD', size: 11),
        pw.SizedBox(height: 6),
        pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          pw.Container(width: 49, height: 55, color: _pale, alignment: pw.Alignment.center,
            child: photo == null ? _text('PHOTO', size: 7) :
              pw.Image(pw.MemoryImage(photo), fit: pw.BoxFit.cover)),
          pw.SizedBox(width: 6),
          pw.Expanded(child: _identity(student)),
        ]),
        pw.Spacer(), _text('Authorized signature: __________________', size: 7),
      ])));
    return doc.save();
  }
  static Future<Uint8List> certificate(StudentDocumentFolder student, DateTime issued) async {
    final logo = await _logo();
    final doc = pw.Document();
    doc.addPage(pw.Page(pageFormat: PdfPageFormat.a4.landscape,
      margin: const pw.EdgeInsets.all(30),
      build: (_) => pw.Container(padding: const pw.EdgeInsets.all(35),
        decoration: pw.BoxDecoration(border: pw.Border.all(color: _navy, width: 2)),
        child: pw.Column(mainAxisAlignment: pw.MainAxisAlignment.center, children: [
          pw.Image(logo, width: 65, height: 65),
          pw.SizedBox(height: 12), _text(_school, size: 25, bold: true),
          pw.SizedBox(height: 15), _text('ENROLLMENT CERTIFICATE', size: 30, bold: true),
          pw.SizedBox(height: 20), _text('This is to certify that the school records identify', size: 14),
          pw.SizedBox(height: 10), _text(student.name, size: 25, bold: true, maxLines: 2),
          pw.SizedBox(height: 10),
          _text('Admission No. ' + student.registrationNo + ' | Class ' + student.classLabel, size: 14),
          if (student.guardianName.isNotEmpty) _text('Guardian: ' + student.guardianName, size: 13),
          pw.SizedBox(height: 12),
          _text(student.active ? 'as currently enrolled at the school.' : 'as an archived student record.', size: 14),
          pw.SizedBox(height: 32),
          pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
            _text('Issued: ' + _date(issued), size: 12),
            _text('Principal / authorized signature: __________________', size: 12),
          ]),
        ]))));
    return doc.save();
  }
}
