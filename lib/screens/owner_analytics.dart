import '../data/analytics_period.dart';
import 'analytics_period_selector.dart';
import 'dart:async';
import 'dart:math' as math;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../data/examination_repository.dart';
import '../data/finance_models.dart';
import '../data/inventory_department_analytics.dart';
import '../data/school_errors.dart';
import 'dashboard_slide_deck.dart';

const dashboardPurple = Color(0xFF6325A6);

/// Static chart-shaped placeholders: no looping animation or fake values.
class DashboardSkeleton extends StatelessWidget {
  const DashboardSkeleton({super.key, this.full = false});
  final bool full;

  @override
  Widget build(BuildContext context) {
    Widget block(double height, {double? width}) => Container(
      width: width, height: height,
      decoration: BoxDecoration(
        color: const Color(0xFFE9E4F0),
        borderRadius: BorderRadius.circular(8),
      ),
    );
    return Semantics(
      label: 'Loading school data',
      child: Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              block(18, width: 155),
              const SizedBox(height: 12),
              block(12, width: 100),
              if (full) ...[
                const SizedBox(height: 20),
                Row(children: [
                  Expanded(child: block(70)),
                  const SizedBox(width: 12),
                  Expanded(child: block(70)),
                ]),
              ],
              const SizedBox(height: 18),
              SizedBox(height: 108, child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (final h in [35.0, 76.0, 52.0, 95.0, 68.0, 105.0])
                    Expanded(child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 5),
                      child: block(h),
                    )),
                ],
              )),
              const SizedBox(height: 12),
              block(10, width: 115),
            ],
          ),
        ),
      ),
    );
  }
}

class _Metric {
  const _Metric(this.label, this.value, {this.money = false, this.percent = false});
  final String label;
  final double value;
  final bool money, percent;
  String get formatted => money ? financeMoney(value.round()) :
      percent ? '${value.toStringAsFixed(1)}%' : value.toStringAsFixed(0);
}

class _Report {
  const _Report(this.title, this.subtitle, this.metrics, {this.note = ''});
  final String title, subtitle, note;
  final List<_Metric> metrics;
}

class OwnerAnalytics extends StatefulWidget {
  const OwnerAnalytics({super.key, required this.slideshow,this.refreshRevision=0,this.leadingGroups=const [],this.period});
  final AnalyticsPeriod? period;
  final List<List<Widget>> leadingGroups;
  final int refreshRevision;
  final bool slideshow;

  @override
  State<OwnerAnalytics> createState() => _OwnerAnalyticsState();
}

class _OwnerAnalyticsState extends State<OwnerAnalytics> {
  final _db = FirebaseFirestore.instance;
  late AnalyticsPeriod _period=widget.period??AnalyticsPeriod.current();
  void _selectPeriod(AnalyticsPeriod p){setState((){_period=p;_finance=_loadFinance();_canteen=_loadInventory('canteen');_stationery=_loadInventory('stationery');_attendance=_loadAttendance();_exams=_loadExams();_observeLoads();});}
  late var _finance = _loadFinance();
  late var _canteen = _loadInventory('canteen');
  late var _stationery = _loadInventory('stationery');
  late var _attendance = _loadAttendance();
  late var _exams = _loadExams();
  static const _titles = [
    'Cash flow', 'Tuition fees', 'Transport fees', 'Other fees',
    'Salary', 'Expenses', 'Canteen sales', 'Stationery sales',
    'Attendance', 'Examination status', 'Marks completion', 'Marks performance',
  ];

  @override
  void initState() {
    super.initState();
    // Start all reports once, even if the saved slideshow opens on only one.
    // Attach an error listener now; each FutureBuilder still receives its error.
    _observeLoads();
  }
  void _observeLoads(){
    for (final future in [_finance, _canteen, _stationery, _attendance, _exams]) {
      unawaited(future.then<void>((_) {}, onError: (Object _, StackTrace __) {}));
    }
  }

  @override
  void didUpdateWidget(covariant OwnerAnalytics oldWidget) {
    super.didUpdateWidget(oldWidget);
    if(oldWidget.refreshRevision!=widget.refreshRevision||oldWidget.period!=widget.period){
      _period=widget.period??_period;
      _finance=_loadFinance();_canteen=_loadInventory('canteen');_stationery=_loadInventory('stationery');_attendance=_loadAttendance();_exams=_loadExams();_observeLoads();
    }
  }

  Future<List<_Report>> _loadFinance() async {
    final period=_period;
    final db = _db;
    final results = await Future.wait([
      for (final collection in [
        'finance_ledger', 'finance_fee_bills', 'finance_salary_bills',
        'finance_recurring_bills',
      ])
        analyticsDocuments(period.constrain(db.collection(collection),collection=='finance_ledger'?'postedMonth':'month')),
    ]).timeout(const Duration(seconds: 30));
    final ledger = results[0].map(FinanceEntry.fromSnapshot).toList();
    final fees = results[1].map(FinanceBill.fromSnapshot).toList();
    final salaries = results[2].map(FinanceBill.fromSnapshot).toList();
    final expenses = results[3].map(FinanceBill.fromSnapshot).toList();
    final label = period.label;
    _Metric cash(String label, int amount) => _Metric(label, amount.toDouble(), money: true);
    int sumEntries(bool Function(FinanceEntry) include) => ledger.where(include)
        .fold<int>(0, (sum, entry) => sum + entry.amountMinor);
    final credit = sumEntries((e) => e.direction == 'credit');
    final debit = sumEntries((e) => e.direction == 'debit');
    List<_Metric> billMetrics(Iterable<FinanceBill> bills) {
      final total = bills.fold<int>(0, (s, b) => s + b.amountMinor);
      final paid = bills.fold<int>(0, (s, b) => s + b.paidMinor);
      return [cash('Billed', total), cash('Paid against bills', paid),
        cash('Outstanding', bills.fold<int>(0, (s, b) => s + math.max(0, b.remainingMinor)))];
    }
    final other = fees.where((b) => b.category == 'one_time').toList();
    return [
      _Report('Cash flow', '$label • posted cash transactions', [
        cash('Credit', credit), cash('Debit', debit), cash('Net cash flow', credit - debit),
      ]),
      for (final category in ['tuition', 'transport'])
        _Report(category == 'tuition' ? 'Tuition fees' : 'Transport fees',
          '$label • bills issued in selected period',
          billMetrics(fees.where((b) => b.category == category))),
      _Report('Other fees', '$label • amount billed by fee type', [
        ...billMetrics(other),
        for (final type in {...financeOneTimeCategories, ...other.map((b) => b.subcategory)})
          if (type.isNotEmpty)
            cash(type, other.where((b) => b.subcategory == type)
              .fold<int>(0, (sum, b) => sum + b.amountMinor)),
      ], note: 'Fee type bars show billed amounts, not additional revenue.'),
      _Report('Salary', '$label • salary bills', billMetrics(salaries)),
      _Report('Expenses', '$label • recurring bills and cash payments', [
        ...billMetrics(expenses),
        cash('Non-salary cash debits', sumEntries((e) => e.direction == 'debit' && e.category != 'salary')),
      ], note: 'Cash payments and bill totals are different measures; do not add them.'),
    ];
  }

  Future<List<_Report>> _loadInventory(String department) async {
    final period=_period;
    final data = await InventoryDepartmentAnalyticsRepository(firestore: _db).load(
      department: department, period: period.scope==AnalyticsScope.all?InventoryReportPeriod.all:period.scope==AnalyticsScope.year?InventoryReportPeriod.year:InventoryReportPeriod.month,
      year: period.year, month: period.month,
    ).timeout(const Duration(seconds: 30));
    final title = department == 'canteen' ? 'Canteen sales' : 'Stationery sales';
    return [
      _Report(title, period.label+' • PKR', [
        _Metric('Sales value', data.salesMinor.toDouble(), money: true),
        _Metric('Stock purchases', data.purchaseMinor.toDouble(), money: true),
        if (data.completeCostCoverage)
          _Metric('Estimated gross profit', data.estimatedProfitMinor.toDouble(), money: true),
      ], note: '${data.stockUnits} units in stock now • ${data.soldUnits} units sold.'
          '${data.completeCostCoverage ? '' : ' Profit unavailable: purchase costs missing.'}'
          '${data.limited ? ' History limit reached; totals may be incomplete.' : ''}'
          ' Profit is estimated using current purchase costs.'),
    ];
  }

  Future<List<_Report>> _loadAttendance() async {
    final period=_period;
    final days=await analyticsDocuments(period.constrain(_db.collection('attendance_days'),'date',days:true));
    final counts=<String,int>{};
    for(var i=0;i<days.length;i+=8){
      final snapshots=await Future.wait(days.skip(i).take(8).map((d)=>d.reference.collection('marks').get(const GetOptions(source:Source.server))));
      for(final snapshot in snapshots){for(final mark in snapshot.docs){
        final status=mark.data()['status'];if(status is String)counts.update(status,(v)=>v+1,ifAbsent:()=>1);
      }}
    }
    return [_Report('Attendance', period.label+' • recorded class registers', [
      for (final status in ['present', 'absent', 'late', 'leave', 'unmarked'])
        _Metric(status[0].toUpperCase() + status.substring(1), (counts[status] ?? 0).toDouble()),
    ], note: '${days.length} class registers recorded. Missing registers are not counted as absences.')];
  }

  Future<List<_Report>> _loadExams() async {
    final period=_period;
    final papers=(await analyticsDocuments(period.constrain(_db.collection('examinations'),'examDate',days:true))).where((p)=>p.data()['active']==true||p.data()['resultStatus']=='released').toList();
    int status(String value) => papers.where((p) => (p.data()['resultStatus'] ?? 'draft') == value).length;
    final managed = papers.where((p) => p.data()['cycleId'] != null).toList();
    final expected = managed.fold<int>(0, (n, p) => n + examStrings(p.data()['expectedStudentIds']).length);
    final marked = managed.fold<int>(0, (n, p) {
      final d = p.data();
      return n + examStrings(d['markedStudentIds']).toSet()
        .intersection(examStrings(d['expectedStudentIds']).toSet()).length;
    });
    final eligible = papers.where((p) => p.data()['resultStatus'] == 'released').toList()
      ..sort((a,b) => (b.data()['examDate'] ?? '').toString().compareTo((a.data()['examDate'] ?? '').toString()));
    final sample = eligible.take(10).toList();
    List<_Metric> performance = [];
    var performanceUnavailable = false;
    try {
    final scoresByPaper = await Future.wait([
      for (final p in sample) () async {
        final max = p.data()['maxMarks'];
        final scores = await p.reference.collection('marks').get(const GetOptions(source: Source.server));
        final values = scores.docs.map((d) => d.data()['score']).whereType<num>()
            .where((v) => max is num && max > 0 && v >= 0 && v <= max).toList();
        if (max is! num || max <= 0 || values.isEmpty) return null;
        return _Metric('${p.data()['className'] ?? ''} • ${p.data()['subject'] ?? p.id}',
          values.fold<double>(0, (s, v) => s + v.toDouble()) / values.length / max * 100,
          percent: true);
      }(),
    ]).timeout(const Duration(seconds: 25));
    performance = scoresByPaper.whereType<_Metric>().toList();
    } catch (_) {
      performanceUnavailable = true;
    }
    return [
      _Report('Examination status', period.label+' • recorded papers and tests',[
        _Metric('Draft papers', status('draft').toDouble()),
        _Metric('Submitted for review', status('submitted').toDouble()),
        _Metric('Released papers', status('released').toDouble()),
      ],note:papers.length.toString()+' papers in selected period.'),
      _Report('Marks completion', period.label+' • managed term papers', [
        _Metric('Marks recorded', marked.toDouble()),
        _Metric('Marks pending', math.max(0, expected - marked).toDouble()),
      ], note: 'Based on the examination roster ledger; excludes older unmanaged papers.'),
      _Report('Marks performance', 'Mean percentage • latest 10 released papers in loaded records', performance,
        note: performanceUnavailable ? 'Marks could not be loaded. Refresh to retry.' : 'Only recorded valid scores are included. Not a school-wide average.'),
    ];
  }

  Widget _report(int index) {
    final (future, offset) = switch (index) {
      <= 5 => (_finance, index),
      6 => (_canteen, 0),
      7 => (_stationery, 0),
      8 => (_attendance, 0),
      _ => (_exams, index - 9),
    };
    return FutureBuilder<List<_Report>>(
      key: ValueKey(index),
      future: future,
      builder: (context, snapshot) {
        if (snapshot.hasError) return Card(child: ListTile(
          title: Text(_titles[index]), subtitle: Text(schoolErrorMessage(snapshot.error!)),
        ));
        if (snapshot.connectionState==ConnectionState.waiting||!snapshot.hasData) return const DashboardSkeleton();
        return _ReportCard(
          key: ValueKey(index),
          report: snapshot.data![offset],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context)=>LayoutBuilder(builder:(context,c){
    final columns=c.maxWidth>=900?3:c.maxWidth>=580?2:1;
    final height=columns==1?330.0:280.0;
    final groups=[
      ...widget.leadingGroups,
      for(var i=0;i<_titles.length;i+=2) [_report(i),_report(i+1)],
    ];
    final rows=(groups.fold<int>(1,(n,g)=>math.max(n,g.length))/columns).ceil();
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      if(widget.period==null)AnalyticsPeriodSelector(value:_period,onChanged:_selectPeriod),
      DashboardSlideDeck(label:'graph group',compactControls:true,height:height*rows+DashboardGraphPage.gap*(rows-1),
        autoplay:widget.slideshow,interval:const Duration(seconds:10),pages:[
          for(final group in groups)DashboardGraphPage(cards:group,columns:columns,cardHeight:height),
        ]),
    ]);
  });
}

class _ReportCard extends StatelessWidget {
  const _ReportCard({super.key, required this.report});
  final _Report report;
  @override
  Widget build(BuildContext context) {
    final max = report.metrics.fold<double>(1, (v,m) => math.max(v, m.value.abs()));
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(report.title,maxLines:2,overflow:TextOverflow.ellipsis, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          Text(report.subtitle,maxLines:2,overflow:TextOverflow.ellipsis, style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 11)),
          const SizedBox(height: 10),
          if (report.metrics.isEmpty) const Text('No records available for this report.'),
          for (final metric in report.metrics) ...[
            Row(children: [
              Expanded(child: Text(metric.label,maxLines:2,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:12))),
              const SizedBox(width: 8),
              Flexible(child:FittedBox(fit:BoxFit.scaleDown,alignment:Alignment.centerRight,child:Text(metric.formatted, style: const TextStyle(fontWeight: FontWeight.w700,fontSize:12)))),
            ]),
            const SizedBox(height: 5),
            TweenAnimationBuilder<double>(
              tween: Tween(begin: 0.0, end: metric.value.abs() / max),
              duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 850),
              curve: Curves.easeOutCubic,
              builder: (context, fraction, _) => Container(
                height: 9,
                decoration: BoxDecoration(color: const Color(0xFFECE8F4), borderRadius: BorderRadius.circular(5)),
                child: FractionallySizedBox(
                  alignment: Alignment.centerLeft,
                  widthFactor: fraction.clamp(0.0, 1.0).toDouble(),
                  child: DecoratedBox(decoration: BoxDecoration(
                    color: metric.value < 0 ? const Color(0xFFC54859) : dashboardPurple,
                    borderRadius: BorderRadius.circular(5),
                  )),
                ),
              ),
            ),
            const SizedBox(height: 8),
          ],
          if (report.note.isNotEmpty) Text(report.note, style: const TextStyle(fontSize: 11, color: Color(0xFF68647D))),
        ]),
      ),
    );
  }
}
