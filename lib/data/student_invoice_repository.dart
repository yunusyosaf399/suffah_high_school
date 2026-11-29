import 'package:cloud_firestore/cloud_firestore.dart';

import 'finance_models.dart';

/// A read-only invoice snapshot, never a payment or a new financial obligation.
class InvoiceMonth {
  InvoiceMonth(this.month);
  final String month;
  int tuitionPaid = 0, tuitionDue = 0, transportPaid = 0, transportDue = 0;
  bool hasTuition = false, hasTransport = false;
  int get due => tuitionDue + transportDue;
}

class StudentFeeInvoice {
  StudentFeeInvoice({
    required this.throughMonth,
    required this.months,
    required this.otherFees,
    required this.materialDue,
  });
  final String throughMonth;
  final List<InvoiceMonth> months;
  final Map<String, int> otherFees;
  final int materialDue;
  int get tuitionDue => months.fold(0, (n, m) => n + m.tuitionDue);
  int get transportDue => months.fold(0, (n, m) => n + m.transportDue);
  int get overdueTuition => months.where((m) => m.month.compareTo(throughMonth) < 0)
      .fold(0, (n, m) => n + m.tuitionDue);
  int get overdueTransport => months.where((m) => m.month.compareTo(throughMonth) < 0)
      .fold(0, (n, m) => n + m.transportDue);
  int get otherDue => otherFees.values.fold(0, (a, b) => a + b);
  int get totalDue => tuitionDue + transportDue + otherDue + materialDue;

  static String otherCategory(FinanceBill bill) =>
      bill.subcategory.trim().isEmpty ? 'Other' : bill.subcategory;

  factory StudentFeeInvoice.build({
    required DateTime through,
    required Iterable<FinanceBill> bills,
    Set<String> includeOther = const {},
    int materialDue = 0,
    bool includeTransport = true,
  }) {
    final end = financeMonth(through);
    final start = financeMonth(DateTime(through.year, through.month - 11));
    final months = <String, InvoiceMonth>{
      for (var i = 11; i >= 0; i--)
        financeMonth(DateTime(through.year, through.month - i)):
          InvoiceMonth(financeMonth(DateTime(through.year, through.month - i))),
    };
    final extras = <String, int>{};
    for (final bill in bills) {
      if (!RegExp(r'^\d{4}-(0[1-9]|1[0-2])$').hasMatch(bill.month)) {
        if (!bill.isPaid) {
          throw StateError('An unpaid fee has an invalid month. Correct it before generating the invoice.');
        }
        continue;
      }
      if (bill.month.compareTo(end) > 0) continue;
      final due = bill.remainingMinor > 0 ? bill.remainingMinor : 0;
      if (bill.category == 'one_time') {
        final category = otherCategory(bill);
        if (includeOther.contains(category) && due > 0) {
          extras.update(category, (v) => v + due, ifAbsent: () => due);
        }
      } else if (bill.category == 'tuition' ||
          (includeTransport && bill.category == 'transport')) {
        // Keep the full displayed year and every older unpaid month, with no
        // arbitrary historical cutoff. Older paid-in-full bills need no row.
        if (bill.month.compareTo(start) < 0 && due == 0) continue;
        final row = months.putIfAbsent(bill.month, () => InvoiceMonth(bill.month));
        if (bill.category == 'tuition') {
          row.hasTuition = true;
          row.tuitionPaid += bill.paidMinor;
          row.tuitionDue += due;
        } else {
          row.hasTransport = true;
          row.transportPaid += bill.paidMinor;
          row.transportDue += due;
        }
      }
    }
    final sorted = months.values.toList()..sort((a, b) => a.month.compareTo(b.month));
    return StudentFeeInvoice(
      throughMonth: end, months: sorted, otherFees: extras,
      materialDue: materialDue > 0 ? materialDue : 0,
    );
  }
}

/// One half-A4 slip. Every monthly and additional-fee row belongs to
/// exactly one part; the complete invoice balance is never split or duplicated
/// in the underlying financial records.
class InvoicePrintPart {
  const InvoicePrintPart({
    required this.months, required this.extras,
    required this.number, required this.count,
  });
  final List<InvoiceMonth> months;
  final List<MapEntry<String, int>> extras;
  final int number, count;
}

/// Bound the row count so both tables, identity, and totals fit in each slip.
/// Exceptional histories continue on another slip instead of dropping dues
/// or shrinking the invoice to an unreadable size.
List<InvoicePrintPart> planInvoicePrintParts(StudentFeeInvoice invoice) {
  const maxRows = 17;
  final extras = <MapEntry<String, int>>[
    ...invoice.otherFees.entries,
    if (invoice.materialDue > 0)
      MapEntry('Stationery / materials', invoice.materialDue),
  ];
  final rows = <({List<InvoiceMonth> months, List<MapEntry<String, int>> extras})>[];
  var monthOffset = 0;
  var extraOffset = 0;
  do {
    final months = invoice.months.skip(monthOffset).take(maxRows).toList();
    monthOffset += months.length;
    final charges = extras.skip(extraOffset).take(maxRows - months.length).toList();
    extraOffset += charges.length;
    rows.add((months: months, extras: charges));
  } while (monthOffset < invoice.months.length || extraOffset < extras.length);
  return [
    for (var i = 0; i < rows.length; i++)
      InvoicePrintPart(months: rows[i].months, extras: rows[i].extras,
        number: i + 1, count: rows.length),
  ];
}

class StudentInvoiceRepository {
  StudentInvoiceRepository({FirebaseFirestore? firestore})
      : _db = firestore ?? FirebaseFirestore.instance;
  final FirebaseFirestore _db;

  Future<Map<String, List<FinanceBill>>> loadBills(Set<String> studentIds) async {
    if (studentIds.isEmpty) return {};
    Query<Map<String, dynamic>> query = _db.collection('finance_fee_bills');
    if (studentIds.length == 1) {
      query = query.where('studentId', isEqualTo: studentIds.first);
    }
    // No orderBy, date restriction or limit: include all historical bills.
    final snapshot = await query.get(const GetOptions(source: Source.server))
        .timeout(const Duration(seconds: 60));
    final result = <String, List<FinanceBill>>{};
    for (final doc in snapshot.docs) {
      final bill = FinanceBill.fromSnapshot(doc);
      if (studentIds.contains(bill.studentId)) {
        (result[bill.studentId] ??= []).add(bill);
      }
    }
    return result;
  }

  Future<Map<String, int>> loadMaterialDues(Set<String> studentIds) async {
    if (studentIds.isEmpty) return {};
    Query<Map<String, dynamic>> query = _db.collection('inventory_sales')
        .where('customerType', isEqualTo: 'student');
    if (studentIds.length == 1) {
      query = query.where('customerId', isEqualTo: studentIds.first);
    }
    final snapshot = await query.get(const GetOptions(source: Source.server))
        .timeout(const Duration(seconds: 60));
    final result = <String, int>{};
    for (final doc in snapshot.docs) {
      final data = doc.data();
      final id = data['customerId'];
      if (id is! String || !studentIds.contains(id) ||
          data['department'] != 'stationery') continue;
      // Legacy immediate-payment sales do not have a credit balance field.
      final paid = data['paidMinor'];
      final total = data['totalMinor'];
      if (paid is! num || total is! num) continue;
      final due = total.toInt() - paid.toInt();
      if (due > 0) result.update(id, (n) => n + due, ifAbsent: () => due);
    }
    return result;
  }
}
