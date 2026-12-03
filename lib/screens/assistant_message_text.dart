import 'package:flutter/material.dart';

/// Render common AI Markdown inline formatting without loading remote images,
/// executing HTML, opening links, or losing text selection.
class AssistantMessageText extends StatelessWidget {
 const AssistantMessageText(this.text,{super.key});
 final String text;
 static final _token=RegExp(r'\*\*([^*\n]+)\*\*|\*([^*\n]+)\*|\x60([^\x60\n]+)\x60');
 static List<InlineSpan> spans(String value,TextStyle base){
 final out=<InlineSpan>[];
 var offset=0;
 for(final match in _token.allMatches(value)){
 if(match.start>offset)out.add(TextSpan(text:value.substring(offset,match.start)));
 if(match.group(1)!=null){
 out.add(TextSpan(text:match.group(1),style:base.copyWith(fontWeight:FontWeight.bold)));
 }else if(match.group(2)!=null){
 out.add(TextSpan(text:match.group(2),style:base.copyWith(fontStyle:FontStyle.italic)));
 }else{
 out.add(TextSpan(text:match.group(3),style:base.copyWith(fontFamily:'monospace')));
 }
 offset=match.end;
 }
 if(offset<value.length)out.add(TextSpan(text:value.substring(offset)));
 return out;
 }
 @override Widget build(BuildContext context){
 final base=DefaultTextStyle.of(context).style;
 return SelectableText.rich(TextSpan(style:base,children:spans(text,base)));
 }
}
