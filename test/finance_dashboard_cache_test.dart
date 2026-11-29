import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:suffah_high_school/data/finance_models.dart';
import 'package:suffah_high_school/data/finance_repository.dart';
import 'package:suffah_high_school/screens/finance_analytics_tab.dart';

class _Repository extends FinanceRepository {
  int calls = 0;
  int settingsCalls = 0;
  Completer<FinanceOverview>? pending;
  @override
  Future<FinanceOverview> loadOverview({DateTime? at}) {
    calls++;
    return (pending = Completer<FinanceOverview>()).future;
  }
  @override
  Future<Map<String, dynamic>?> loadDashboardPreferences() async {
    settingsCalls++;
    return null;
  }
}

FinanceOverview overview(int credit) => FinanceOverview(
  months: [FinanceMonthSummary(month: financeMonth(DateTime.now()), creditsMinor: credit)],
  unpaidFeesMinor: 50000, unpaidSalariesMinor: 0,
  unpaidExpensesMinor: 0, recentEntries: const [],
);

void main() {
  testWidgets('finance preview keeps data and settings across scrolling and refresh',
      (tester) async {
    final repo = _Repository();
    final controller = ScrollController();
    var revision = 0;
    late StateSetter rebuild;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: StatefulBuilder(
      builder: (context, update) {
        rebuild = update;
        return ListView(controller: controller, children: [
          FinanceDashboardPreview(repository: repo, refreshRevision: revision),
          for (var i = 0; i < 20; i++) SizedBox(height: 150, child: Text('Module $i')),
        ]);
      },
    ))));
    await tester.pump();
    expect(repo.calls, 1);
    repo.pending!.complete(overview(123400));
    await tester.pumpAndSettle();
    expect(find.text('Rs 1,234.00'), findsWidgets);
    controller.jumpTo(1800);
    await tester.pumpAndSettle();
    controller.jumpTo(0);
    await tester.pumpAndSettle();
    expect(repo.calls, 1);
    expect(repo.settingsCalls, 1);
    expect(find.text('Rs 1,234.00'), findsWidgets);
    rebuild(() => revision++);
    await tester.pump();
    expect(repo.calls, 2);
    expect(find.text('Rs 1,234.00'), findsWidgets);
    expect(find.text('Syncing · showing saved totals'), findsOneWidget);
    repo.pending!.complete(overview(234500));
    await tester.pumpAndSettle();
    expect(find.text('Rs 2,345.00'), findsWidgets);
    await tester.tap(find.byTooltip('Refresh financial data'));
    await tester.pump();
    repo.pending!.completeError(StateError('Offline'));
    await tester.pumpAndSettle();
    expect(find.text('Rs 2,345.00'), findsWidgets);
    expect(find.text('Sync failed · showing last saved totals'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });
}
