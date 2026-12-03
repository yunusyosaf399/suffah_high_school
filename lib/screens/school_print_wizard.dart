import 'dart:async';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:file_picker/file_picker.dart';
import 'package:pdfrx/pdfrx.dart';

/// Preview and direct Windows printing, without an external print dialog.
class SchoolPrintWizard extends StatefulWidget {
  const SchoolPrintWizard({super.key, required this.bytes, required this.name,this.finishPaper=false});
  final bool finishPaper;
  final Uint8List bytes;
  final String name;
  @override
  State<SchoolPrintWizard> createState() => _SchoolPrintWizardState();
}

class _SchoolPrintWizardState extends State<SchoolPrintWizard> {
  static const _channel = MethodChannel('suffah/print');
  bool get _windows => !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;
  bool get _android => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  static const _androidPrint = MethodChannel('suffah/android_print');
  List<Map<String, dynamic>> _printers = [];
  String? _printer;
  bool _loading = false, _printing = false, _saving = false, _all = true;
  bool _printersRequested = false;
  bool _paperExported=false;
  int _previewAttempt = 0;
  int _printDpi = 300;
  Timer? _previewTimer;
  bool _previewSlow = false;
  Widget? _previewWidget;
  PdfDocument? _document;
  String? _printerError;
  int _pages = 0;
  bool get _landscape=>_document!=null&&_document!.pages.isNotEmpty&&_document!.pages.first.width>_document!.pages.first.height;
  String? _error, _progress;
  final _copies = TextEditingController(text: '1');
  final _from = TextEditingController(text: '1');
  final _to = TextEditingController(text: '1');

  @override
  void initState() {
    super.initState();
    _watchPreview();
  }

  void _watchPreview() {
    _previewTimer?.cancel();
    _previewTimer = Timer(const Duration(seconds: 15), () {
      if (mounted && _pages == 0) setState(() => _previewSlow = true);
    });
  }

  void _retryPreview() {
    if (_printing) return;
    setState(() {
      _document = null;
      _pages = 0;
      _previewSlow = false;
      _previewAttempt++;
      _printersRequested = false;
      _previewWidget = null;
    });
    _watchPreview();
  }

  // Keep the same viewer and byte source when settings change. Callbacks can
  // arrive during layout or after a retry; update state only after that frame.
  void _documentChanged(PdfDocument? doc, int attempt) {
    if (doc == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || attempt != _previewAttempt || doc.pages.isEmpty) return;
      final count = doc.pages.length;
      if (identical(_document, doc) && _pages == count) return;
      _previewTimer?.cancel();
      setState(() {
        _document = doc;
        _pages = count;
        _previewSlow = false;
        if (_all) _to.text = count.toString();
      });
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _viewerReady(PdfDocument doc, PdfViewerController controller, int attempt) {
    // Some viewer versions deliver readiness separately from document change.
    _documentChanged(doc, attempt);
    if (!mounted || attempt != _previewAttempt || !_windows || _printersRequested) return;
    _printersRequested = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && attempt == _previewAttempt) _loadPrinters();
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  Future<void> _loadPrinters() async {
    if (!_windows || _loading || _printing) return;
    setState(() { _loading = true; _printerError = null; });
    try {
      final list = (await _channel.invokeListMethod<dynamic>('printers')
          .timeout(const Duration(seconds: 15)) ?? [])
          .map((p) => Map<String, dynamic>.from(p as Map)).toList();
      if (!mounted) return;
      setState(() {
        _printers = list;
        if (!list.any((p) => p['name'] == _printer)) {
          _printer = null;
          for (final p in list) {
            if (_printer == null || p['default'] == true) _printer = p['name'] as String;
          }
        }
      });
    } on MissingPluginException {
      if (mounted) setState(() => _printerError =
        'Native printer service is not loaded. Stop the app and rebuild Windows; hot reload is not enough.');
    } catch (e) {
      if (mounted) setState(() => _printerError = 'Printer discovery failed: ' + e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Widget _preview() {
    final attempt = _previewAttempt;
    return _previewWidget ??= PdfViewer.data(
      widget.bytes,
      key: ValueKey(attempt),
      sourceName: widget.name + '-' + identityHashCode(widget.bytes).toString() + '-' + attempt.toString(),
      useProgressiveLoading: true,
      params: PdfViewerParams(
        onDocumentChanged: (doc) => _documentChanged(doc, attempt),
        onViewerReady: (doc, controller) => _viewerReady(doc, controller, attempt),
        loadingBannerBuilder: (context, downloaded, total) => const Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            CircularProgressIndicator(),
            SizedBox(height: 12),
            Text('Loading PDF preview…'),
          ]),
        ),
        errorBannerBuilder: (context, error, stackTrace, ref) => Center(
          child: Padding(padding: const EdgeInsets.all(20),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Text('Could not open PDF.'),
              const SizedBox(height: 8),
              SelectableText(error.toString()),
              TextButton(onPressed: _retryPreview, child: const Text('Retry preview')),
            ]),
          ),
        ),
      ),
    );
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      final path = await FilePicker.platform.saveFile(
        dialogTitle: 'Save generated PDF',
        fileName: widget.name.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_') + '.pdf',
        bytes: widget.bytes,
      );
      if (mounted && path != null) {setState(()=>_paperExported=true);_message('PDF saved.');}
    } catch (e) {
      if (mounted) _message('Could not save PDF: $e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _finishPaper()async{
    final confirm=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:const Text('Complete examination paper?'),
      content:Text(_paperExported?'The PDF was saved or sent to the printer. Completing clears temporary questions and chat.':'Save the PDF or complete printing first. Continuing now permanently discards temporary questions and chat.'),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Keep editing')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Complete & clear'))]));
    if(confirm==true&&mounted)Navigator.pop(context,true);
  }

  void _message(String text) => ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(text)));

  Future<void> _printAndroid() async {
    if(_printing||_saving||_pages==0)return;
    setState((){_printing=true;_error=null;});
    try{
      await _androidPrint.invokeMethod<void>('printPdf',{'bytes':widget.bytes,'name':widget.name,'pages':_pages,'landscape':_landscape});
      if(mounted)_message('Android print dialog opened.');
    }catch(e){
      if(mounted)setState(()=>_error='Could not open Android printing: $e');
    }finally{if(mounted)setState(()=>_printing=false);}
  }

  Future<void> _print() async {
    final document = _document;
    if (_printing || _loading || _printer == null || _pages == 0 || document == null) return;
    final copies = int.tryParse(_copies.text);
    final first = _all ? 1 : int.tryParse(_from.text);
    final last = _all ? _pages : int.tryParse(_to.text);
    if (copies == null || copies < 1 || copies > 20 ||
        first == null || last == null || first < 1 || last > _pages || first > last) {
      _message('Enter a valid page range and 1–20 copies.');
      return;
    }
    setState(() { _printing = true; _error = null; _progress = 'Preparing print job…'; });
    bool started = false;
    try {
      await _channel.invokeMethod<void>('begin', {'printer': _printer!, 'name': widget.name, 'landscape': _landscape});
      started = true;
      final total = (last - first + 1) * copies;
      var done = 0;
      for (var copy = 0; copy < copies; copy++) {
        for (var n = first; n <= last; n++) {
          if (mounted) setState(() => _progress = 'Sending page ' + (done + 1).toString() + ' of ' + total.toString() + '…');
          final page = document.pages[n - 1];
          final scale = _printDpi / 72;
          final width = (page.width * scale).round();
          final height = (page.height * scale).round();
          final image = await page.render(width: width, height: height,
            fullWidth: width.toDouble(), fullHeight: height.toDouble(),
            backgroundColor: 0xffffffff);
          if (image == null) throw StateError('Could not render page $n.');
          try {
            await _channel.invokeMethod<void>('page', {
              'width': image.width, 'height': image.height, 'pixels': image.pixels,
              'pointsWidth': page.width, 'pointsHeight': page.height,
            });
          } finally {
            image.dispose();
          }
          done++;
        }
      }
      await _channel.invokeMethod<void>('finish');
      started = false;
      if (mounted) {setState(()=>_paperExported=true);_message('Print job submitted to $_printer.');}
    } catch (e) {
      if (started) {
        try { await _channel.invokeMethod<void>('abort'); } catch (_) {}
      }
      if (mounted) setState(() => _error = 'Print failed: $e');
    } finally {
      // The preview owns the document; do not dispose it here.
      if (mounted) setState(() { _printing = false; _progress = null; });
    }
  }

  @override
  void dispose() {
    _previewTimer?.cancel();
    _copies.dispose();
    _from.dispose();
    _to.dispose();
    super.dispose();
  }

  Widget _number(TextEditingController controller, String label) => TextField(
    controller: controller, enabled: !_printing,
    keyboardType: TextInputType.number,
    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
    decoration: InputDecoration(labelText: label, border: const OutlineInputBorder()),
  );

  Widget _settings() => ListView(padding: const EdgeInsets.all(20), children: [
    Text('Print settings', style: Theme.of(context).textTheme.titleLarge),
    const SizedBox(height: 12),
    Text(_pages == 0 ? 'Opening PDF…' : '$_pages pages • A4 '+(_landscape?'landscape':'portrait')),
    if (_previewSlow && _pages == 0) ...[
      const SizedBox(height: 8),
      const Text('Preview is taking longer than expected. The PDF is already generated; you can save it or retry the preview.'),
      TextButton(onPressed: _retryPreview, child: const Text('Retry PDF preview')),
    ],
    const SizedBox(height: 16),
    if (_android)...[
      const Text('Use the Android print service to choose a printer, copies or Save as PDF.'),
      const SizedBox(height:12),
      FilledButton.icon(onPressed:_printing||_saving||_pages==0?null:_printAndroid,icon:const Icon(Icons.print_outlined),label:const Text('Print')),
    ]else if (!_windows) const Text('Use Save PDF on this device.')
    else ...[
      Row(children: [
        const Expanded(child: Text('Printer')),
        IconButton(tooltip: 'Refresh printers', onPressed: _loading || _printing ? null : _loadPrinters,
          icon: const Icon(Icons.refresh)),
      ]),
      if (_loading) const LinearProgressIndicator()
      else if (_printerError != null) SelectableText(_printerError!)
      else if (!_printersRequested && _document == null) const Text('Waiting for PDF preview…')
      else if (_printers.isEmpty) const Text('No direct-print printer found. Add a printer in Windows Settings, then refresh.')
      else DropdownButtonFormField<String>(
        key: ValueKey(_printer),
        initialValue: _printer, isExpanded: true,
        decoration: const InputDecoration(border: OutlineInputBorder()),
        items: [for (final p in _printers) DropdownMenuItem(
          value: p['name'] as String, child: Text(p['name'] as String, overflow: TextOverflow.ellipsis))],
        onChanged: _printing ? null : (value) => setState(() => _printer = value),
      ),
      const SizedBox(height: 16),
      _number(_copies, 'Copies'),
      const SizedBox(height: 12),
      SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('All pages'),
        value: _all, onChanged: _printing ? null : (v) => setState(() => _all = v)),
      if (!_all) Row(children: [
        Expanded(child: _number(_from, 'From')), const SizedBox(width: 8),
        Expanded(child: _number(_to, 'To')),
      ]),
      const SizedBox(height: 16),
      DropdownButtonFormField<int>(
        initialValue: _printDpi,
        decoration: const InputDecoration(labelText: 'Print quality', border: OutlineInputBorder()),
        items: const [
          DropdownMenuItem(value: 150, child: Text('Fast • 150 dpi')),
          DropdownMenuItem(value: 200, child: Text('Standard • 200 dpi')),
          DropdownMenuItem(value: 300, child: Text('High • 300 dpi')),
        ],
        onChanged: _printing ? null : (value) {
          if (value != null) setState(() => _printDpi = value);
        },
      ),
      const SizedBox(height: 8),
      Text('Fit to printable area • $_printDpi dpi'),
      const SizedBox(height: 12),
      FilledButton.icon(onPressed: _loading || _printing || _printer == null || _pages == 0 ? null : _print,
        icon: const Icon(Icons.print_outlined), label: const Text('Print')),
    ],
    if (_progress != null) ...[
      const SizedBox(height: 16), const LinearProgressIndicator(),
      const SizedBox(height: 8), Text(_progress!),
    ],
    if (_error != null) ...[
      const SizedBox(height: 12),
      SelectableText(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
    ],
  ]);

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_printing,
    child: Scaffold(
      appBar: AppBar(title: const Text('Print wizard'), actions: [
        TextButton.icon(onPressed: _saving || _printing ? null : _save,
          icon: const Icon(Icons.download_outlined), label: const Text('Save PDF')),
        if(widget.finishPaper)TextButton(onPressed:_printing||_saving||_pages==0?null:_finishPaper,child:const Text('Complete paper')),
        const SizedBox(width: 8),
      ]),
      body: LayoutBuilder(builder: (context, constraints) {
        final preview = _preview();
        if (constraints.maxWidth >= 720) return Row(children: [
          Expanded(child: preview),
          const VerticalDivider(width: 1),
          SizedBox(width: 320, child: _settings()),
        ]);
        return Column(children: [
          Expanded(child: preview),
          const Divider(height: 1),
          SizedBox(height: constraints.maxHeight * .43, child: _settings()),
        ]);
      }),
    ),
  );
}
