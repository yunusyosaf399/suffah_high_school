import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Global search entry is deliberately visible before its backend is built.
/// This preview does not claim to return school data.
class GlobalSearchEntry extends StatelessWidget {
  const GlobalSearchEntry({super.key, required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: colors.surface,
      borderRadius: BorderRadius.circular(13),
      child: InkWell(
        borderRadius: BorderRadius.circular(13),
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 60),
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
          decoration: BoxDecoration(
            border: Border.all(color: colors.outlineVariant),
            borderRadius: BorderRadius.circular(13),
          ),
          child: Row(
            children: [
              Icon(Icons.search_rounded, color: colors.primary, size: 23),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text(
                      'Global search',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Students, reports, invoices, files & photos',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 7),
              Text(
                'Soon',
                style: TextStyle(
                  color: colors.onSurfaceVariant,
                  fontSize: 11,
                ),
              ),
              const SizedBox(width: 3),
              Icon(Icons.chevron_right, size: 19, color: colors.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }
}

class SchoolNavigationTarget {
  const SchoolNavigationTarget(this.id,this.title,this.section,this.kind,this.open,{this.keywords='',this.shortcut=''});
  final String id,title,section,kind,keywords,shortcut;
  final VoidCallback open;
}

class GlobalSearchPage extends StatefulWidget {
  const GlobalSearchPage({super.key,this.modules=const {},this.targets=const []});
  final Map<String,VoidCallback> modules;
  final List<SchoolNavigationTarget> targets;
  @override
  State<GlobalSearchPage> createState()=>_GlobalSearchPageState();
}
class _GlobalSearchPageState extends State<GlobalSearchPage>{
  final _input=TextEditingController();
  final _focus=FocusNode();
  final _resultsScroll=ScrollController();
  String _kind='All',_section='All';
  int _selected=0;
  bool _opening=false;
  List<SchoolNavigationTarget> get _all=>[
    ...widget.targets,
    for(final e in widget.modules.entries)SchoolNavigationTarget(e.key,e.key,e.key,'Screens',e.value),
  ];
  List<SchoolNavigationTarget> get _results{
    final terms=_input.text.toLowerCase().trim().split(RegExp(r'\s+')).where((s)=>s.isNotEmpty);
    final results=_all.where((t){
      final haystack='${t.title} ${t.section} ${t.kind} ${t.keywords}'.toLowerCase();
      return (_kind=='All'||t.kind==_kind)&&(_section=='All'||t.section==_section)&&terms.every(haystack.contains);
    }).toList();
    final query=_input.text.trim().toLowerCase();
    if(query.isNotEmpty){
      int rank(SchoolNavigationTarget t)=>t.title.toLowerCase()==query?0:t.title.toLowerCase().startsWith(query)?1:t.title.toLowerCase().contains(query)?2:3;
      results.sort((a,b){final n=rank(a).compareTo(rank(b));return n==0?a.title.compareTo(b.title):n;});
    }
    return results;
  }
  void _reset(){setState(()=>_selected=0);if(_resultsScroll.hasClients)_resultsScroll.jumpTo(0);}
  void _move(int delta){
    final items=_results;if(items.isEmpty)return;
    setState(()=>_selected=(_selected+delta).clamp(0,items.length-1).toInt());
    if(_resultsScroll.hasClients){
      final p=_resultsScroll.position;
      final start=_selected*64.0,end=start+64;
      if(start<p.pixels)_resultsScroll.jumpTo(start.clamp(0.0,p.maxScrollExtent).toDouble());
      else if(end>p.pixels+p.viewportDimension)_resultsScroll.jumpTo((end-p.viewportDimension).clamp(0.0,p.maxScrollExtent).toDouble());
    }
  }
  void _open(SchoolNavigationTarget target){
    if(_opening)return;_opening=true;
    if(widget.targets.isEmpty){target.open();return;}
    Navigator.of(context).pop();
    WidgetsBinding.instance.addPostFrameCallback((_)=>target.open());
  }
  KeyEventResult _key(FocusNode node,KeyEvent event){
    if(event is! KeyDownEvent&&event is! KeyRepeatEvent)return KeyEventResult.ignored;
    final key=event.logicalKey;
    if(key==LogicalKeyboardKey.arrowDown||key==LogicalKeyboardKey.arrowUp){_move(key==LogicalKeyboardKey.arrowDown?1:-1);return KeyEventResult.handled;}
    if(key==LogicalKeyboardKey.enter||key==LogicalKeyboardKey.numpadEnter){final items=_results;if(items.isNotEmpty)_open(items[_selected.clamp(0,items.length-1).toInt()]);return KeyEventResult.handled;}
    if(key==LogicalKeyboardKey.escape){Navigator.of(context).maybePop();return KeyEventResult.handled;}
    return KeyEventResult.ignored;
  }
  @override
  void dispose(){_input.dispose();_focus.dispose();_resultsScroll.dispose();super.dispose();}
  @override
  Widget build(BuildContext context){
    final colors=Theme.of(context).colorScheme;
    final sections=['All',..._all.map((t)=>t.section).toSet()];
    final items=_results;
    return Scaffold(appBar:AppBar(title:const Text('Global search')),body:SafeArea(child:Center(child:ConstrainedBox(
      constraints:const BoxConstraints(maxWidth:880),
      child:Padding(padding:const EdgeInsets.all(16),child:Column(children:[
        CallbackShortcuts(bindings:{
          const SingleActivator(LogicalKeyboardKey.arrowDown):()=>_move(1),
          const SingleActivator(LogicalKeyboardKey.arrowUp):()=>_move(-1),
          const SingleActivator(LogicalKeyboardKey.escape):()=>Navigator.of(context).maybePop(),
        },child:Focus(onKeyEvent:_key,child:TextField(controller:_input,focusNode:_focus,autofocus:true,
          decoration:const InputDecoration(prefixIcon:Icon(Icons.search),hintText:'Find a screen, tab or action'),
          onChanged:(_)=>_reset(),onSubmitted:(_){if(items.isNotEmpty)_open(items[_selected.clamp(0,items.length-1).toInt()]);}))),
        const SizedBox(height:10),
        Row(children:[
          Expanded(child:DropdownButtonFormField<String>(value:_section,isExpanded:true,decoration:const InputDecoration(labelText:'Section',isDense:true),
            items:[for(final s in sections)DropdownMenuItem(value:s,child:Text(s,overflow:TextOverflow.ellipsis))],
            onChanged:(v){_section=v??'All';_reset();_focus.requestFocus();})),
          const SizedBox(width:10),
          Expanded(child:DropdownButtonFormField<String>(value:_kind,isExpanded:true,decoration:const InputDecoration(labelText:'Type',isDense:true),
            items:[for(final s in const ['All','Screens','Tabs','Actions'])DropdownMenuItem(value:s,child:Text(s))],
            onChanged:(v){_kind=v??'All';_reset();_focus.requestFocus();})),
        ]),
        const SizedBox(height:8),
        Align(alignment:Alignment.centerLeft,child:Text('↑ ↓ Select  •  Enter Open  •  Esc Close  •  Tab Filters',style:TextStyle(fontSize:11,color:colors.onSurfaceVariant))),
        const Divider(),
        Expanded(child:items.isEmpty?const Center(child:Text('No matching destinations')):ListView.builder(
          controller:_resultsScroll,itemExtent:64,itemCount:items.length,itemBuilder:(context,i){
            final t=items[i];return ListTile(key:ValueKey(t.id),selected:i==_selected,selectedTileColor:colors.primaryContainer.withValues(alpha:.55),
              leading:Icon(t.kind=='Tabs'?Icons.tab:t.kind=='Actions'?Icons.bolt_outlined:Icons.arrow_outward),
              title:Text(t.title,maxLines:1,overflow:TextOverflow.ellipsis),
              subtitle:Text('${t.section} · ${t.kind}',maxLines:1,overflow:TextOverflow.ellipsis),
              trailing:t.shortcut.isEmpty?const Icon(Icons.chevron_right):Text(t.shortcut,style:const TextStyle(fontSize:11)),
              onTap:()=>_open(t));
          })),
        Text('${items.length} destinations · Navigation search only',style:TextStyle(fontSize:11,color:colors.onSurfaceVariant)),
      ])),
    ))));
  }
}
