import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:suffah_high_school/screens/assistant_message_text.dart';

void main(){
 test('bold and italic delimiters are rendered as styles',(){
 final spans=AssistantMessageText.spans('A **bold** and *italic* reply.',const TextStyle()).whereType<TextSpan>().toList();
 expect(spans.map((s)=>s.text).join(),'A bold and italic reply.');
 expect(spans.firstWhere((s)=>s.text=='bold').style?.fontWeight,FontWeight.bold);
 expect(spans.firstWhere((s)=>s.text=='italic').style?.fontStyle,FontStyle.italic);
 });
 test('remote links and HTML remain inert text',(){
 const value='<script>alert(1)</script> https://example.com';
 expect(AssistantMessageText.spans(value,const TextStyle()).map((s)=>s.toPlainText()).join(),value);
 });
}
