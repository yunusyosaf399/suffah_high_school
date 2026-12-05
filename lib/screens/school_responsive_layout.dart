import 'package:flutter/material.dart';

/// Responsive split based on available module width rather than the screen
/// width, so it also behaves correctly inside a persistent desktop sidebar.
class SchoolResponsivePair extends StatelessWidget {
  const SchoolResponsivePair({super.key,required this.first,required this.second,
    this.breakpoint=420,this.firstFlex=1,this.secondFlex=1,this.spacing=10});
  final Widget first,second;
  final double breakpoint,spacing;
  final int firstFlex,secondFlex;
  @override Widget build(BuildContext context)=>LayoutBuilder(builder:(context,constraints){
    final scale=MediaQuery.textScalerOf(context).scale(14)/14;
    if(constraints.maxWidth<breakpoint*scale){
      return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        first,SizedBox(height:spacing),second,
      ]);
    }
    return Row(crossAxisAlignment:CrossAxisAlignment.center,children:[
      Expanded(flex:firstFlex,child:first),SizedBox(width:spacing),
      Expanded(flex:secondFlex,child:second),
    ]);
  });
}

/// Keep wide tables accessible on touch screens and with a desktop mouse.
/// Each table owns its controller rather than using the page's vertical one.
class SchoolHorizontalTable extends StatefulWidget {
  const SchoolHorizontalTable({super.key,required this.child});
  final Widget child;
  @override State<SchoolHorizontalTable> createState()=>_SchoolHorizontalTableState();
}
class _SchoolHorizontalTableState extends State<SchoolHorizontalTable>{
  final _scroll=ScrollController();
  @override void dispose(){_scroll.dispose();super.dispose();}
  @override Widget build(BuildContext context)=>Scrollbar(
    controller:_scroll,thumbVisibility:true,
    notificationPredicate:(notification)=>notification.metrics.axis==Axis.horizontal,
    child:SingleChildScrollView(controller:_scroll,scrollDirection:Axis.horizontal,
      padding:const EdgeInsets.only(bottom:10),child:widget.child));
}
