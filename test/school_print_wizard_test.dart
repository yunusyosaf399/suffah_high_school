import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:suffah_high_school/screens/school_pdf_preview.dart';
import 'package:suffah_high_school/screens/school_print_wizard.dart';

final _png=base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jr6sAAAAASUVORK5CYII=');
SchoolPdfPreviewPage _frame(int page)=>SchoolPdfPreviewPage(png:_png,page:page,count:2,landscape:false);
void main(){
  testWidgets('font selection regenerates; failed render preserves last successful PDF and can retry',(tester)async{
    tester.view.physicalSize=const Size(1280,800);
    tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final initial=Uint8List.fromList([11]);
    Completer<SchoolPdfPreviewPage>? pending;
    var updated=11.0;
    var builds=0;
    await tester.pumpWidget(MaterialApp(home:SchoolPrintWizard(
      bytes:initial,name:'Test paper',
      rebuildPaper:(size)async{builds++;return Uint8List.fromList([size.toInt()]);},
      onPaperFontSizeChanged:(size)=>updated=size,
      previewLoader:(bytes,page)async{
        if(bytes.first==11)return _frame(page);
        pending=Completer<SchoolPdfPreviewPage>();
        return pending!.future;
      },
    )));
    await tester.pumpAndSettle();
    expect(find.text('Page 1 of 2'),findsOneWidget);
    expect(find.text('Current PDF: 11 pt. School branding stays fixed.'),findsOneWidget);
    await tester.tap(find.byType(DropdownButtonFormField<double>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('9 pt').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds:400));
    expect(builds,1);
    expect(find.text('Regenerating paper…'),findsOneWidget);
    expect(find.text('Page 1 of 2'),findsOneWidget);
    pending!.completeError(StateError('Simulated render failure'));
    await tester.pumpAndSettle();
    expect(updated,11);
    expect(find.text('Current PDF: 11 pt. School branding stays fixed.'),findsOneWidget);
    expect(find.textContaining('Could not open the preview'),findsOneWidget);
    await tester.tap(find.widgetWithText(OutlinedButton,'Reload preview'));
    await tester.pump();
    expect(builds,2);
    pending!.complete(_frame(1));
    await tester.pumpAndSettle();
    expect(updated,9);
    expect(find.text('Current PDF: 9 pt. School branding stays fixed.'),findsOneWidget);
    expect(tester.takeException(),isNull);
  });
  testWidgets('initial loading times out, retry succeeds, and stale work cannot update a closed route',(tester)async{
    tester.view.physicalSize=const Size(1280,800);
    tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final requests=<Completer<SchoolPdfPreviewPage>>[];
    await tester.pumpWidget(MaterialApp(home:Builder(builder:(context)=>Scaffold(body:TextButton(
      onPressed:()=>Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>SchoolPrintWizard(
        bytes:Uint8List.fromList([11]),name:'Paper',
        previewLoader:(bytes,page){final c=Completer<SchoolPdfPreviewPage>();requests.add(c);return c.future;},
      ))),child:const Text('Open print'),
    )))));
    await tester.tap(find.text('Open print'));await tester.pump();await tester.pump(const Duration(milliseconds:400));
    expect(requests.length,1);
    await tester.pump(const Duration(seconds:21));await tester.pump();
    expect(find.textContaining('Preview timed out'),findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton,'Retry preview'));
    await tester.pump();
    expect(requests.length,2);
    requests[1].complete(_frame(1));await tester.pumpAndSettle();
    expect(find.text('Page 1 of 2'),findsOneWidget);
    requests[0].complete(_frame(2));await tester.pumpAndSettle();
    expect(find.text('Page 1 of 2'),findsOneWidget);
    await tester.tap(find.byTooltip('Next PDF page'));await tester.pump();
    expect(requests.length,3);
    await tester.tap(find.byTooltip('Back'));await tester.pumpAndSettle();
    expect(find.text('Open print'),findsOneWidget);
    requests[2].complete(_frame(2));await tester.pumpAndSettle();
    expect(tester.takeException(),isNull);
  });
}
