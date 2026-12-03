import 'package:flutter/material.dart';
import '../data/paper_math.dart';
import '../data/exam_paper.dart';

class PaperFormattedText extends StatelessWidget {
  const PaperFormattedText(this.text,{super.key});
  final String text;
  @override
  Widget build(BuildContext context){
    try{
      final parts=paperMathParts(text),size=DefaultTextStyle.of(context).style.fontSize??16;
      final color=Theme.of(context).colorScheme.onSurface;
      return Column(crossAxisAlignment:paperRtl(text)?CrossAxisAlignment.end:CrossAxisAlignment.start,children:[
        for(final part in parts)
          if(part.math!=null)Padding(padding:const EdgeInsets.symmetric(vertical:3),child:Directionality(
            textDirection:TextDirection.ltr,child:SingleChildScrollView(scrollDirection:Axis.horizontal,child:_node(part.math!,size,color))))
          else if(part.text.trim().isNotEmpty)Text(part.text.trim(),textDirection:paperRtl(part.text)?TextDirection.rtl:TextDirection.ltr),
      ]);
    }on FormatException catch(e){
      return Text(e.message.toString(),style:TextStyle(color:Theme.of(context).colorScheme.error));
    }
  }
  Widget _node(PaperMathNode n,double size,Color color){
    Widget child(int i,[double scale=1])=>_node(n.children[i],size*scale,color);
    switch(n.kind){
      case 'row':return Row(mainAxisSize:MainAxisSize.min,children:[for(final c in n.children)_node(c,size,color)]);
      case 'frac':return Padding(padding:const EdgeInsets.symmetric(horizontal:3),child:IntrinsicWidth(child:Column(
        mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          Container(alignment:Alignment.center,padding:const EdgeInsets.symmetric(horizontal:3,vertical:2),
            decoration:BoxDecoration(border:Border(bottom:BorderSide(color:color))),child:child(0,.85)),
          Container(alignment:Alignment.center,padding:const EdgeInsets.only(top:2),child:child(1,.85)),
        ])));
      case 'sqrt':return Row(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text('√',style:TextStyle(fontSize:size*1.25)),
        Container(decoration:BoxDecoration(border:Border(top:BorderSide(color:color))),child:child(0)),
      ]);
      case 'sup':case 'sub':return Row(mainAxisSize:MainAxisSize.min,
        crossAxisAlignment:n.kind=='sup'?CrossAxisAlignment.start:CrossAxisAlignment.end,children:[
          child(0),Padding(padding:EdgeInsets.only(top:n.kind=='sub'?size*.65:0,bottom:n.kind=='sup'?size*.65:0),child:child(1,.7)),
        ]);
      default:return Text(n.text,style:TextStyle(fontSize:size));
    }
  }
}
class PaperInstructionPreview extends StatelessWidget {
  const PaperInstructionPreview(this.value,{super.key});
  final String value;
  @override
  Widget build(BuildContext context)=>Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    for(final line in paperInstructionLines(value))Padding(padding:const EdgeInsets.only(bottom:4),child:Text.rich(TextSpan(children:[
      if(line.bullet)const TextSpan(text:'•  '),
      for(final span in line.spans)TextSpan(text:span.text,style:TextStyle(fontWeight:span.bold?FontWeight.bold:FontWeight.normal)),
    ]),textDirection:paperRtl(line.spans.map((s)=>s.text).join())?TextDirection.rtl:TextDirection.ltr)),
  ]);
}
