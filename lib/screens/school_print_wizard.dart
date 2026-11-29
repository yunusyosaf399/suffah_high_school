import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:file_picker/file_picker.dart';
import 'package:pdfrx/pdfrx.dart';

/// Preview and direct Windows printing, without an external print dialog.
class SchoolPrintWizard extends StatefulWidget {
  const SchoolPrintWizard({super.key, required this.bytes, required this.name});
  final Uint8List bytes;
  final String name;
  @override
  State<SchoolPrintWizard> createState() => _SchoolPrintWizardState();
}

class _SchoolPrintWizardState extends State<SchoolPrintWizard> {
  static const _channel = MethodChannel('suffah/print');
  bool get _windows => !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;
  List<Map<String, dynamic>> _printers = [];
  String? _printer;
  bool _loading = true, _printing = false, _saving = false, _all = true;
  int _pages = 0;
  String? _error, _progress;
  final _copies = TextEditingController(text: '1');
  final _from = TextEditingController(text: '1');
  final _to = TextEditingController(text: '1');

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      final doc = await PdfDocument.openData(widget.bytes);
      final count = doc.pages.length;
      await doc.dispose();
      final list = _windows
          ? (await _channel.invokeListMethod<dynamic>('printers') ?? [])
              .map((p) => Map<String, dynamic>.from(p as Map)).toList()
          : <Map<String, dynamic>>[];
      if (!mounted) return;
      setState(() {
        _pages = count;
        _to.text = count.toString();
        _printers = list;
        _printer = null;
        for (final p in list) {
          if (_printer == null || p['default'] == true) _printer = p['name'] as String;
        }
      });
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      final path = await FilePicker.platform.saveFile(
        dialogTitle: 'Save generated PDF',
        fileName: widget.name.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_') + '.pdf',
        bytes: widget.bytes,
      );
      if (mounted && path != null) _message('PDF saved.');
    } catch (e) {
      if (mounted) _message('Could not save PDF: $e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _message(String text) => ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(text)));

  Future<void> _print() async {
    if (_printing || _loading || _printer == null || _pages == 0) return;
    final copies = int.tryParse(_copies.text);
    final first = _all ? 1 : int.tryParse(_from.text);
    final last = _all ? _pages : int.tryParse(_to.text);
    if (copies == null || copies < 1 || copies > 20 ||
        first == null || last == null || first < 1 || last > _pages || first > last) {
      _message('Enter a valid page range and 1–20 copies.');
      return;
    }
    setState(() { _printing = true; _error = null; _progress = 'Preparing print job…'; });
    PdfDocument? document;
    bool started = false;
    try {
      document = await PdfDocument.openData(widget.bytes);
      await _channel.invokeMethod<void>('begin', {'printer': _printer!, 'name': widget.name});
      started = true;
      final total = (last - first + 1) * copies;
      var done = 0;
      for (var copy = 0; copy < copies; copy++) {
        for (var n = first; n <= last; n++) {
          if (mounted) setState(() => _progress = 'Sending page ' + (done + 1).toString() + ' of ' + total.toString() + '…');
          final page = document.pages[n - 1];
          const scale = 300 / 72;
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
      if (mounted) _message('Print job submitted to $_printer.');
    } catch (e) {
      if (started) {
        try { await _channel.invokeMethod<void>('abort'); } catch (_) {}
      }
      if (mounted) setState(() => _error = 'Print failed: $e');
    } finally {
      try { await document?.dispose(); } finally {
        if (mounted) setState(() { _printing = false; _progress = null; });
      }
    }
  }

  @override
  void dispose() {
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
    Text('$_pages pages • A4 portrait'),
    const SizedBox(height: 16),
    if (!_windows) const Text('Direct printing is available on Windows. Use Save PDF on this device.')
    else ...[
      Row(children: [
        const Expanded(child: Text('Printer')),
        IconButton(tooltip: 'Refresh printers', onPressed: _loading || _printing ? null : _load,
          icon: const Icon(Icons.refresh)),
      ]),
      if (_loading) const LinearProgressIndicator()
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
      const Text('Fit to printable area • 300 dpi'),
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
        const SizedBox(width: 8),
      ]),
      body: LayoutBuilder(builder: (context, constraints) {
        final preview = PdfViewer.data(widget.bytes, sourceName: widget.name);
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
