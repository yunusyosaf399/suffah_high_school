import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/school_errors.dart';
import '../data/school_leaving_certificate.dart';
import '../data/student_documents_repository.dart';
import 'school_print_wizard.dart';

class SchoolLeavingCertificatePage extends StatefulWidget {
  const SchoolLeavingCertificatePage({super.key, required this.student, required this.role});
  final StudentDocumentFolder student;
  final String role;

  @override
  State<SchoolLeavingCertificatePage> createState() => _SchoolLeavingCertificatePageState();
}

class _SchoolLeavingCertificatePageState extends State<SchoolLeavingCertificatePage> {
  final _form = GlobalKey<FormState>();
  final _inputs = {for (final field in leavingFields) field.key: TextEditingController()};
  List<String> _warnings = [];
  Uint8List? _template;
  bool _loading = true, _busy = false, _confirmed = false, _customTemplate = false;
  String? _error;
  static const _dates = {'issued', 'dob', 'admitted', 'leaving'};
  static const _duplicates = {'bodyRoll', 'bodySession'};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (!canManageStudentDocuments(widget.role) || widget.student.status == 'draft') {
      setState(() { _loading = false; _error = 'Certificate access denied.'; });
      return;
    }
    setState(() { _loading = true; _error = null; _confirmed = false; });
    try {
      final draft = await LeavingCertificateRepository().load(widget.student, role: widget.role);
      if (!mounted) return;
      for (final entry in _inputs.entries) {
        entry.value.text = draft.values[entry.key] ?? '';
      }
      _warnings = draft.warnings;
      if (_template == null) {
        try {
          final data = await rootBundle.load(leavingTemplateAsset);
          if (!mounted) return;
          _template = Uint8List.fromList(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes));
        } catch (_) {
          // A development checkout can lack the binary asset. Allow the
          // authorized operator to select the original local image instead.
        }
      }
    } catch (error) {
      if (mounted) _error = schoolErrorMessage(error);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  void dispose() {
    for (final controller in _inputs.values) {
      controller.dispose();
    }
    super.dispose();
  }

  void _message(String message) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _chooseTemplate() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final picked = await FilePicker.platform.pickFiles(type: FileType.custom,
        allowedExtensions: ['png', 'jpg', 'jpeg', 'webp'], withData: true);
      if (!mounted || picked == null) return;
      final file = picked.files.single;
      final bytes = file.bytes;
      if (bytes == null || bytes.isEmpty || bytes.length > 5 * 1024 * 1024) {
        _message('Select the original certificate image, up to 5 MiB.');
        return;
      }
      setState(() { _template = bytes; _customTemplate = true; _confirmed = false; });
    } catch (error) { _message(schoolErrorMessage(error)); }
    finally { if (mounted) setState(() => _busy = false); }
  }

  void _changed(String key, String value) {
    if (key == 'dob') _inputs['dobWords']!.text = leavingBirthWords(value.trim());
    if (_confirmed) setState(() => _confirmed = false);
  }

  Future<void> _pickDate(String key) async {
    final now = DateTime.now();
    final first = DateTime(1900), last = DateTime(now.year + 5, 12, 31);
    final saved = parseLeavingDate(_inputs[key]!.text.trim());
    final initial = saved == null || saved.isBefore(first) || saved.isAfter(last) ? now : saved;
    final selected = await showDatePicker(context: context,
      firstDate: first, lastDate: last, initialDate: initial);
    if (!mounted || selected == null) return;
    final value = leavingDate(selected);
    _inputs[key]!.text = value;
    _changed(key, value);
  }

  String? _validate(LeavingField field, String? input) {
    final value = (input ?? '').trim();
    if (field.required && value.isEmpty) return 'Required';
    if (_dates.contains(field.key) && value.isNotEmpty && parseLeavingDate(value) == null) {
      return 'Use YYYY-MM-DD';
    }
    if (value.contains('\n') || value.contains('\r')) return 'Use one line';
    if (field.key == 'leaving') {
      final date = parseLeavingDate(value);
      final admitted = parseLeavingDate(_inputs['admitted']!.text.trim());
      if (date != null && admitted != null && date.isBefore(admitted)) {
        return 'Must not precede admission';
      }
    }
    return null;
  }

  Widget _field(LeavingField field) => TextFormField(
    controller: _inputs[field.key], enabled: !_busy,
    maxLength: field.width < 150 ? 35 : 140,
    decoration: InputDecoration(labelText: field.label + (field.required ? ' *' : ''),
      border: const OutlineInputBorder(), counterText: '',
      hintText: _dates.contains(field.key) ? 'YYYY-MM-DD' : null,
      suffixIcon: _dates.contains(field.key) ? IconButton(
        tooltip: 'Select date', onPressed: _busy ? null : () => _pickDate(field.key),
        icon: const Icon(Icons.calendar_today_outlined)) : null),
    validator: (value) => _validate(field, value),
    onChanged: (value) => _changed(field.key, value),
  );

  Future<void> _preview() async {
    if (_busy || !_confirmed || _template == null || !canManageStudentDocuments(widget.role)) return;
    if (!(_form.currentState?.validate() ?? false)) return;
    final values = {for (final entry in _inputs.entries) entry.key: entry.value.text.trim()};
    values['bodyRoll'] = values['roll']!;
    values['bodySession'] = values['session']!;
    setState(() => _busy = true);
    try {
      final pdf = await LeavingCertificatePdf.build(values, _template!);
      if (!mounted) return;
      final no = values['certificateNo']!.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '-');
      await Navigator.of(context).push<void>(MaterialPageRoute(
        builder: (_) => SchoolPrintWizard(bytes: pdf, name: 'School-Leaving-Certificate-' + no),
      ));
    } catch (error) { _message(schoolErrorMessage(error)); }
    finally { if (mounted) setState(() => _busy = false); }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('School Leaving Certificate')),
    body: _loading ? const Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
      CircularProgressIndicator(), SizedBox(height: 16),
      Text('Loading student, attendance, fees and released results…'),
    ])) : _error != null ? Center(child: Padding(padding: const EdgeInsets.all(20),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(_error!), const SizedBox(height: 12),
        OutlinedButton(onPressed: _load, child: const Text('Retry')),
      ]))) : Form(key: _form, child: LayoutBuilder(builder: (context, constraints) {
      final wide = constraints.maxWidth >= 740;
      final fields = leavingFields.where((f) => !_duplicates.contains(f.key)).toList();
      return ListView(padding: const EdgeInsets.all(16), children: [
        Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 1050),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(widget.student.name, style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 6),
            const Text('Review the prefilled school data. Blank fields require verified information; this action does not change enrollment or issue a saved certificate number.'),
            const SizedBox(height: 12),
            if (_template != null) Center(child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520, maxHeight: 240),
              child: Image.memory(_template!, fit: BoxFit.contain,
                errorBuilder: (_, _, _) => const Text('Invalid template. Choose the original image.')),
            )),
            if (_template == null || _customTemplate) ...[
              Text(_template == null
                ? 'The bundled certificate template is missing. Select the supplied original image.'
                : 'Using a locally selected template for this certificate.'),
              Align(alignment: Alignment.centerLeft, child: OutlinedButton.icon(
                onPressed: _busy ? null : _chooseTemplate,
                icon: const Icon(Icons.image_outlined), label: const Text('Select original template'))),
            ],
            if (_warnings.isNotEmpty) Card(child: Padding(padding: const EdgeInsets.all(12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('Some school data needs manual verification', style: TextStyle(fontWeight: FontWeight.bold)),
                for (final warning in _warnings) Text('• ' + warning),
              ]))),
            const SizedBox(height: 16),
            for (var i = 0; i < fields.length; i += wide ? 2 : 1)
              Padding(padding: const EdgeInsets.only(bottom: 12), child: wide
                ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Expanded(child: _field(fields[i])), const SizedBox(width: 12),
                    Expanded(child: i + 1 < fields.length ? _field(fields[i + 1]) : const SizedBox()),
                  ])
                : _field(fields[i])),
            const Text('Attendance and latest released paper cover the current calendar year. Fee balances are not a formal clearance. Confirm library clearance, conduct, promotion and all other details before printing. Signatures remain blank.'),
            CheckboxListTile(contentPadding: EdgeInsets.zero, value: _confirmed,
              onChanged: _busy ? null : (value) => setState(() => _confirmed = value ?? false),
              title: const Text('I have checked the certificate against the official school records.')),
            FilledButton.icon(
              onPressed: _busy || !_confirmed || _template == null ? null : _preview,
              icon: _busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.picture_as_pdf_outlined),
              label: const Text('Generate PDF & preview')),
            const SizedBox(height: 16),
          ]))),
      ]);
    })),
  );
}
