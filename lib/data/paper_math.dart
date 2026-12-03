/// Shared bounded math layout model, used by both Flutter and the PDF renderer.
class PaperMathNode {
  const PaperMathNode(this.kind,{this.text='',this.children=const []});
  final String kind,text;
  final List<PaperMathNode> children;
  double get width {
    switch(kind){
      case 'row':return children.fold<double>(0,(sum,n)=>sum+n.width);
      case 'frac':return (children[0].width>children[1].width?children[0].width:children[1].width)*.85+.8;
      case 'sqrt':return .9+children[0].width;
      case 'sup':case 'sub':return children[0].width+children[1].width*.7;
      default:return text.length*.72;
    }
  }
}
class PaperMathPart {
  const PaperMathPart(this.text,[this.math]);
  final String text;
  final PaperMathNode? math;
}
const _symbols=<String,String>{
  'times':'×','cdot':'·','div':'÷','pm':'±','mp':'∓','le':'≤','leq':'≤',
  'ge':'≥','geq':'≥','ne':'≠','neq':'≠','approx':'≈','infty':'∞',
  'pi':'π','theta':'θ','alpha':'α','beta':'β','gamma':'γ','delta':'δ',
  'lambda':'λ','mu':'μ','sigma':'σ','phi':'φ','omega':'ω','Delta':'Δ',
  'sum':'∑','int':'∫','sin':'sin','cos':'cos','tan':'tan','log':'log','ln':'ln',
  'lim':'lim','rightarrow':'→','circ':'°','angle':'∠','perp':'⊥',
  'in':'∈','cup':'∪','cap':'∩','ldots':'…','quad':'  ','qquad':'    ',
};
class _Parser {
  _Parser(this.source);
  final String source;
  int pos=0;
  bool get end=>pos>=source.length;
  String get current=>end?'':source[pos];
  void spaces(){while(!end&&current.trim().isEmpty){pos++;}}
  PaperMathNode sequence([int depth=0]){
    if(depth>12)throw const FormatException('Equation nesting is too deep.');
    final nodes=<PaperMathNode>[];
    while(!end&&current!='}'){
      if(current.trim().isEmpty){pos++;continue;}
      var node=atom(depth);
      var scripts=0;
      while(!end&&(current=='^'||current=='_')){
        if(++scripts>2)throw const FormatException('Use braces for nested scripts.');
        final op=current;pos++;
        node=PaperMathNode(op=='^'?'sup':'sub',children:[node,argument(depth+1)]);
      }
      nodes.add(node);
    }
    return PaperMathNode('row',children:nodes);
  }
  PaperMathNode argument(int depth){
    spaces();
    if(end||current=='}')throw const FormatException('Missing equation argument.');
    return atom(depth);
  }
  PaperMathNode atom(int depth){
    if(depth>12||end)throw const FormatException('Incomplete or overly nested equation.');
    final ch=current;pos++;
    if(ch=='{'){
      final node=sequence(depth+1);
      if(current!='}'||node.children.isEmpty)throw const FormatException('Missing or empty equation group.');
      pos++;return node;
    }
    if(ch==String.fromCharCode(92)){
      final start=pos;
      while(!end&&RegExp(r'[A-Za-z]').hasMatch(current)){pos++;}
      final command=source.substring(start,pos);
      if(command=='frac'||command=='dfrac'||command=='tfrac'){
        return PaperMathNode('frac',children:[argument(depth+1),argument(depth+1)]);
      }
      if(command=='sqrt'){
        spaces();
        if(current=='[')throw const FormatException('Indexed roots are not supported yet.');
        return PaperMathNode('sqrt',children:[argument(depth+1)]);
      }
      if(command=='left'||command=='right'||command=='mathrm'||command=='mathbf'||command=='text')return argument(depth+1);
      if(_symbols.containsKey(command))return PaperMathNode('text',text:_symbols[command]!);
      if(command.isEmpty&&!end&&r',;! {}%$'.contains(current)){
        final escaped=current;pos++;return PaperMathNode('text',text:escaped==','?' ':escaped);
      }
      throw FormatException('Unsupported equation command: '+command);
    }
    if(ch=='^'||ch=='_'||ch=='}')throw const FormatException('Equation needs a base or matching brace.');
    return PaperMathNode('text',text:ch=='*'?'×':ch);
  }
}
PaperMathNode parsePaperMath(String expression){
  if(expression.trim().isEmpty||expression.length>320)throw const FormatException('Use an equation of 1–320 characters.');
  final parser=_Parser(expression),node=parser.sequence();
  if(!parser.end)throw const FormatException('Unmatched equation brace.');
  if(node.width>36)throw const FormatException('Split long equations into shorter expressions.');
  return node;
}
List<PaperMathPart> paperMathParts(String text){
  final pattern=RegExp(r'\\\(([\s\S]*?)\\\)|\\\[([\s\S]*?)\\\]|\$\$([\s\S]*?)\$\$|\$([^$\n]+)\$');
  final parts=<PaperMathPart>[];
  var start=0;
  for(final match in pattern.allMatches(text)){
    if(match.start>start)parts.add(PaperMathPart(text.substring(start,match.start)));
    final expression=match.group(1)??match.group(2)??match.group(3)??match.group(4)!;
    parts.add(PaperMathPart(expression,parsePaperMath(expression)));
    start=match.end;
  }
  if(start==0&&RegExp(r'\\(?:frac|dfrac|tfrac|sqrt)\b').hasMatch(text)){
    return [PaperMathPart(text,parsePaperMath(text))];
  }
  if(start<text.length)parts.add(PaperMathPart(text.substring(start)));
  for(final part in parts.where((p)=>p.math==null)){
    if(part.text.contains(r'\(')||part.text.contains(r'\[')||part.text.contains(r'\)')||part.text.contains(r'\]')){
      throw const FormatException('Close the equation delimiter.');
    }
  }
  return parts;
}
class PaperInstructionSpan {
  const PaperInstructionSpan(this.text,this.bold);
  final String text;
  final bool bold;
}
class PaperInstructionLine {
  const PaperInstructionLine(this.bullet,this.spans);
  final bool bullet;
  final List<PaperInstructionSpan> spans;
}
List<PaperInstructionLine> paperInstructionLines(String value)=>[
  for(final raw in value.split('\n').map((s)=>s.trim()).where((s)=>s.isNotEmpty))_instruction(raw),
];
PaperInstructionLine _instruction(String raw){
  final bullet=raw.startsWith('- ')||raw.startsWith('• ');
  final line=bullet?raw.substring(2):raw;
  final spans=<PaperInstructionSpan>[];
  var offset=0;
  for(final match in RegExp(r'\*\*(.+?)\*\*').allMatches(line)){
    if(match.start>offset)spans.add(PaperInstructionSpan(line.substring(offset,match.start),false));
    spans.add(PaperInstructionSpan(match.group(1)!,true));offset=match.end;
  }
  if(offset<line.length)spans.add(PaperInstructionSpan(line.substring(offset),false));
  return PaperInstructionLine(bullet,spans);
}
