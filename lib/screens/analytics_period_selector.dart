import 'package:flutter/material.dart';
import '../data/analytics_period.dart';
class AnalyticsPeriodSelector extends StatelessWidget{
  const AnalyticsPeriodSelector({super.key,required this.value,required this.onChanged,this.recentLabel});
  final AnalyticsPeriod value;
  final ValueChanged<AnalyticsPeriod> onChanged;
  final String? recentLabel;
  @override Widget build(BuildContext context){
    final scopes=[if(recentLabel!=null)AnalyticsScope.recent,AnalyticsScope.month,AnalyticsScope.year,AnalyticsScope.all];
    final now=AnalyticsPeriod.current();
    return Padding(padding:const EdgeInsets.symmetric(vertical:6),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      SingleChildScrollView(scrollDirection:Axis.horizontal,child:Row(children:[for(final s in scopes)Padding(padding:const EdgeInsets.only(right:6),child:ChoiceChip(label:Text(s==AnalyticsScope.recent?recentLabel!:s==AnalyticsScope.month?'Monthly':s==AnalyticsScope.year?'Yearly':'All time'),selected:value.scope==s,onSelected:(_)=>onChanged(AnalyticsPeriod(s,value.year,value.month))))])),
      if(value.scope==AnalyticsScope.month||value.scope==AnalyticsScope.year)Wrap(spacing:8,runSpacing:6,children:[
        SizedBox(width:125,child:DropdownButtonFormField<int>(key:ValueKey('analytics_year_'+value.year.toString()),initialValue:value.year,isExpanded:true,decoration:const InputDecoration(labelText:'Year',isDense:true),items:[for(var y=now.year+1;y>=2000;y--)DropdownMenuItem(value:y,child:Text(y.toString()))],onChanged:(v){if(v!=null)onChanged(AnalyticsPeriod(value.scope,v,value.month));})),
        if(value.scope==AnalyticsScope.month)SizedBox(width:170,child:DropdownButtonFormField<int>(key:ValueKey('analytics_month_'+value.month.toString()),initialValue:value.month,isExpanded:true,decoration:const InputDecoration(labelText:'Month',isDense:true),items:[for(var m=1;m<=12;m++)DropdownMenuItem(value:m,child:Text(AnalyticsPeriod.names[m-1]))],onChanged:(v){if(v!=null)onChanged(AnalyticsPeriod(value.scope,value.year,v));})),
      ]),
    ]));
  }
}
