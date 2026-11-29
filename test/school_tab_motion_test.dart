import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:suffah_high_school/screens/school_tab_motion.dart';

void main() {
  testWidgets('lazy tab slides left and right and disposes the outgoing page',
      (tester) async {
    var index = 0;
    late StateSetter update;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: StatefulBuilder(
      builder: (context, setState) {
        update = setState;
        return SchoolSlidingTab(index: index, child: Center(
          child: Text('Page $index'),
        ));
      },
    ))));
    final center = tester.getCenter(find.text('Page 0')).dx;
    update(() => index = 1);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(tester.getCenter(find.text('Page 0')).dx, lessThan(center));
    expect(tester.getCenter(find.text('Page 1')).dx, greaterThan(center));
    await tester.pumpAndSettle();
    expect(find.text('Page 0'), findsNothing);
    expect(tester.getCenter(find.text('Page 1')).dx, closeTo(center, 1));
    update(() => index = 0);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(tester.getCenter(find.text('Page 0')).dx, lessThan(center));
    expect(tester.getCenter(find.text('Page 1')).dx, greaterThan(center));
    await tester.pumpAndSettle();
    expect(find.text('Page 1'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('retained tabs preserve text field state after switching',
      (tester) async {
    var index = 0;
    late StateSetter update;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: StatefulBuilder(
      builder: (context, setState) {
        update = setState;
        return SchoolRetainedTabs(index: index, children: const [
          TextField(key: Key('draft')),
          Center(child: Text('Promotion')),
        ]);
      },
    ))));
    await tester.enterText(find.byKey(const Key('draft')), 'Saved search');
    update(() => index = 1);
    await tester.pumpAndSettle();
    expect(find.text('Promotion'), findsOneWidget);
    expect(find.byKey(const Key('draft')), findsNothing);
    update(() => index = 0);
    await tester.pumpAndSettle();
    expect(find.text('Saved search'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
