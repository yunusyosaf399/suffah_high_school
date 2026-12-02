import 'message_notifications.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../data/school_errors.dart';
import '../data/staff_repository.dart';
import 'teacher_examinations_page.dart';
import 'teacher_attendance_page.dart';
import '../data/school_user_service.dart';
import 'role_portal_pages.dart';
import 'school_settings_page.dart';
import 'syllabus_page.dart';
import 'personal_timetable_page.dart';
import 'syllabus_coverage_picker.dart';
import 'school_data_admin_page.dart';
import 'grade_policy_page.dart';
import 'classwork_scores_page.dart';
import '../data/examination_repository.dart';

class TeacherDashboard extends StatefulWidget {
  const TeacherDashboard({super.key, required this.displayName, required this.staffId,this.permissions=const {}});
  final Map<String,bool> permissions;
  final String displayName;
  final String staffId;
  @override
  State<TeacherDashboard> createState() => _TeacherDashboardState();
}

class _TeacherDashboardState extends State<TeacherDashboard> {
  late final Stream<List<TeacherAssignment>> _assignments =
      StaffRepository().watchAssignmentsForStaff(widget.staffId);

  void _open(Widget page) => Navigator.of(context).push(
    MaterialPageRoute(builder: (_) => page),
  );

  Widget _module(String title, String subtitle, IconData icon,
      VoidCallback onTap) => Card(
    margin: EdgeInsets.zero,
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, size: 27, color: Theme.of(context).colorScheme.primary),
          const Spacer(),
          Text(title, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          Text(subtitle, style: TextStyle(fontSize: 10,
            color: Theme.of(context).colorScheme.onSurfaceVariant)),
        ]),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Teacher portal',
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
        actions: [
          if(schoolPermission(widget.permissions,'messages')) const MessageNotificationBell(),
          const SchoolSettingsButton(),
          IconButton(
            tooltip: 'Sign out',
            onPressed: () => signOutSchool(),
            icon: const Icon(Icons.logout_rounded),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 850),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
              children: [
                Text('Welcome, ${widget.displayName}',
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w800)),
                const SizedBox(height: 5),
                Text('Your assigned classes and academic work.',
                  style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
                const ChangeRequestCard(role:'teacher'),
                const SizedBox(height: 20),
                Text('My teaching assignments',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800)),
                const SizedBox(height: 9),
                StreamBuilder<List<TeacherAssignment>>(
                  stream: _assignments,
                  builder: (context, snapshot) {
                    if (snapshot.hasError) return _TeacherMessage(
                      message: schoolErrorMessage(snapshot.error!),
                      icon: Icons.cloud_off_outlined);
                    if (!snapshot.hasData) return const _TeacherMessage(
                      message: 'Loading your assigned classes…',
                      icon: Icons.hourglass_top_rounded);
                    final assignments = snapshot.data!;
                    if (assignments.isEmpty) return const _TeacherMessage(
                      message: 'No active class or subject assignments have been added yet.',
                      icon: Icons.menu_book_outlined);
                    return Column(children: assignments.map((assignment) => Card(
                      margin: const EdgeInsets.only(bottom: 7),
                      child: ListTile(
                        leading: const CircleAvatar(child: Icon(Icons.school_outlined)),
                        title: Text(assignment.className.isEmpty
                            ? assignment.classId : assignment.className,
                          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                        subtitle: Text(assignment.subject,
                          style: const TextStyle(fontSize: 11)),
                      ),
                    )).toList());
                  },
                ),
                const SizedBox(height: 18),
                Text('Teacher workspace',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800)),
                const SizedBox(height: 10),
                GridView.count(
                  crossAxisCount: MediaQuery.sizeOf(context).width >= 620 ? 4 : 2,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  crossAxisSpacing: 10,
                  mainAxisSpacing: 10,
                  childAspectRatio: 1.12,
                  children: [
                    if(schoolPermission(widget.permissions,'teacher_profile')) _module('My profile & contract','Employment and service details',Icons.person_outline,()=>_open(const TeacherPersonalPage(section:'profile'))),
                    if(schoolPermission(widget.permissions,'teacher_payroll')) _module('My salary','Salary bills, payments and dues',Icons.payments_outlined,()=>_open(const TeacherPersonalPage(section:'salary'))),
                    if(schoolPermission(widget.permissions,'teacher_analytics') && schoolPermission(widget.permissions,'teacher_academics')) _module('Performance analytics','Released subject result outcomes',Icons.insights_outlined,()=>_open(const TeacherPersonalPage(section:'analytics'))),
                    if(schoolPermission(widget.permissions,'messages')) _module('Messages','Contact school administration',Icons.forum_outlined,()=>_open(const SchoolMessagesPage())),
                    if(schoolPermission(widget.permissions,'teacher_academics')) _module('Examinations & marks', 'View exams and enter marks',
                      Icons.fact_check_outlined,
                      () => _open(TeacherExaminationsPage(staffId: widget.staffId))),
                    if(schoolPermission(widget.permissions,'teacher_academics')) _module('Grade Policy','Grading weights and grade bands for your classes',Icons.rule_outlined,()=>_open(TeacherGradePolicyPage(staffId:widget.staffId))),
                    if(schoolPermission(widget.permissions,'teacher_academics')) _module('Class tests', 'Create monthly and class assessments',
                      Icons.quiz_outlined,
                      () => _open(TeacherExaminationsPage(staffId: widget.staffId, testsOnly: true))),
                    if(schoolPermission(widget.permissions,'teacher_classwork')) _module('Assignments', 'Create class assignments',
                      Icons.assignment_outlined,
                      () => _open(TeacherClassworkPage(
                        staffId: widget.staffId, kind: 'assignment'))),
                    if(schoolPermission(widget.permissions,'teacher_classwork')) _module('Homework', 'Set and review homework',
                      Icons.menu_book_outlined,
                      () => _open(TeacherClassworkPage(
                        staffId: widget.staffId, kind: 'homework'))),
                    if(schoolPermission(widget.permissions,'teacher_classwork')) _module('Other activities','Record graded classroom activities',Icons.sports_score,()=>_open(TeacherClassworkPage(staffId:widget.staffId,kind:'activity'))),
                    if(schoolPermission(widget.permissions,'teacher_syllabus')) _module('My timetable','Only your assigned teaching periods',Icons.view_week_outlined,()=>_open(PersonalTimetablePage(role:'teacher',staffId:widget.staffId,teacherName:widget.displayName))),
                    if(schoolPermission(widget.permissions,'teacher_syllabus')) _module('Syllabus & Planning','Assigned curriculum and teaching progress',Icons.menu_book_outlined,()=>_open(SyllabusPage(role:'teacher',staffId:widget.staffId))),
                    if(schoolPermission(widget.permissions,'teacher_attendance')) _module('My class attendance', 'Mark your assigned class',
                      Icons.fact_check_outlined,
                      () => _open(TeacherAttendancePage(
                        staffId: widget.staffId))),

                  ],
                ),
                const SizedBox(height: 18),
                Text('This portal is limited to your linked teacher profile and assigned teaching work.',
                  style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TeacherMessage extends StatelessWidget {
  const _TeacherMessage({required this.message, required this.icon});
  final String message;
  final IconData icon;
  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(20),
      child: Row(children: [
        Icon(icon, color: Theme.of(context).colorScheme.onSurfaceVariant),
        const SizedBox(width: 12),
        Expanded(child: Text(message, style: const TextStyle(fontSize: 12))),
      ]),
    ),
  );
}

class TeacherClassworkPage extends StatefulWidget {
  const TeacherClassworkPage({super.key, required this.staffId, required this.kind});
  final String staffId;
  final String kind;
  @override
  State<TeacherClassworkPage> createState() => _TeacherClassworkPageState();
}

class _TeacherClassworkPageState extends State<TeacherClassworkPage> {
  final _db = FirebaseFirestore.instance;
  late final Stream<List<TeacherAssignment>> _assignments =
      StaffRepository().watchAssignmentsForStaff(widget.staffId);
  void _openScores(String id,Map<String,dynamic> data)=>Navigator.push<void>(context,MaterialPageRoute(builder:(_)=>ClassworkScoresPage(workId:id,work:data,role:'teacher')));
  String get _title => widget.kind == 'homework' ? 'Homework' : widget.kind=='activity'?'Other activities':'Assignments';

  Future<void> _create(List<TeacherAssignment> assignments) async {
    if (assignments.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Ask the school owner to assign you to a class and subject first.')));
      return;
    }
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _ClassworkEditor(
        kind: widget.kind,
        assignments: assignments,
        onSave: (assignment, title, instructions, dueDate, coverage) async {
          final user = FirebaseAuth.instance.currentUser;
          if (user == null) throw StateError('Sign in again to continue.');
          await ExaminationRepository().createAssignment(assignment:assignment,title:title,
            instructions:instructions,dueDate:DateTime.parse(dueDate),syllabusCoverage:coverage,kind:widget.kind,role:'teacher');
        },
      ),
    );
    if (saved == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$_title created.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return const Scaffold(body: Center(child: Text('Sign in again.')));
    final query = _db.collection('classwork')
        .where('staffId', isEqualTo: widget.staffId)
        .limit(100);
    return Scaffold(
      appBar: AppBar(title: Text(_title,
        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700))),
      floatingActionButton: StreamBuilder<List<TeacherAssignment>>(
        stream: _assignments,
        builder: (context, snapshot) => FloatingActionButton.extended(
          onPressed: snapshot.hasData ? () => _create(snapshot.data!) : null,
          icon: const Icon(Icons.add),
          label: Text('New ${widget.kind}'),
        ),
      ),
      body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: query.snapshots(),
        builder: (context, snapshot) {
          if (snapshot.hasError) return _TeacherMessage(
            message: schoolErrorMessage(snapshot.error!), icon: Icons.cloud_off_outlined);
          if (!snapshot.hasData) return const _TeacherMessage(
            message: 'Loading your classwork…', icon: Icons.hourglass_top_rounded);
          final docs = snapshot.data!.docs
              .where((doc) => doc.data()['kind'] == widget.kind &&
                  doc.data()['active'] != false)
              .toList()
            ..sort((a, b) {
              final at = a.data()['createdAt'];
              final bt = b.data()['createdAt'];
              if (at is Timestamp && bt is Timestamp) return bt.compareTo(at);
              return 0;
            });
          if (docs.isEmpty) return _TeacherMessage(
            message: 'No ${widget.kind} created yet. Use the button to add one for an assigned class.',
            icon: Icons.assignment_outlined);
          return ListView.builder(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 88),
            itemCount: docs.length,
            itemBuilder: (context, index) {
              final data = docs[index].data();
              return Card(
                margin: const EdgeInsets.only(bottom: 9),
                child: ListTile(
                  leading: CircleAvatar(child: Icon(widget.kind == 'homework'
                      ? Icons.menu_book_outlined : Icons.assignment_outlined)),
                  title: Text((data['title'] as String?) ?? '',
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                  subtitle: Text(
                    '${data['className'] ?? data['classId']} • ${data['subject']}\nDue: ${data['dueDate'] ?? 'Not set'}',
                    style: const TextStyle(fontSize: 11)),
                  isThreeLine: true,
                  trailing:Wrap(spacing:0,children:[IconButton(tooltip:'Record student marks',icon:const Icon(Icons.fact_check_outlined),onPressed:()=>_openScores(docs[index].id,data)),IconButton(tooltip:'Request edit or archive',icon:const Icon(Icons.edit_note),onPressed:()=>requestSchoolCorrection(context,path:docs[index].reference.path,data:data))]),
                  onTap: () => showModalBottomSheet<void>(
                    context: context,
                    showDragHandle: true,
                    builder: (_) => Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text((data['title'] as String?) ?? '',
                            style: Theme.of(context).textTheme.titleMedium),
                          const SizedBox(height: 10),
                          Text((data['instructions'] as String?) ?? 'No instructions.'),
                          if(data['syllabusCoverage'] is String)Text('Syllabus: '+data['syllabusCoverage'].toString()),
                          const SizedBox(height: 10),
                          Text('Due: ${data['dueDate'] ?? 'Not set'}',
                            style: const TextStyle(fontSize: 12)),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}

class _ClassworkEditor extends StatefulWidget {
  const _ClassworkEditor({required this.kind, required this.assignments, required this.onSave});
  final String kind;
  final List<TeacherAssignment> assignments;
  final Future<void> Function(
    TeacherAssignment assignment, String title, String instructions, String dueDate, String coverage,
  ) onSave;
  @override
  State<_ClassworkEditor> createState() => _ClassworkEditorState();
}

class _ClassworkEditorState extends State<_ClassworkEditor> {
  final _form = GlobalKey<FormState>();
  final _title = TextEditingController();
  final _instructions = TextEditingController();
  late String _assignmentId = widget.assignments.first.id;
  DateTime _dueDate = DateTime.now().add(const Duration(days: 7));
  String _coverage='';
  bool _saving = false;
  String? _error;

  @override
  void dispose() { _title.dispose(); _instructions.dispose(); super.dispose(); }

  Future<void> _save() async {
    if (_saving || !_form.currentState!.validate()) return;
    TeacherAssignment? assignment;
    for (final item in widget.assignments) {
      if (item.id == _assignmentId) assignment = item;
    }
    if (assignment == null) return;
    setState(() { _saving = true; _error = null; });
    try {
      await widget.onSave(
        assignment, _title.text.trim(), _instructions.text.trim(),
        '${_dueDate.year.toString().padLeft(4, '0')}-'
        '${_dueDate.month.toString().padLeft(2, '0')}-'
        '${_dueDate.day.toString().padLeft(2, '0')}', _coverage,
      );
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) setState(() => _error = schoolErrorMessage(error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: Text('New ${widget.kind}', style: const TextStyle(fontSize: 16)),
    content: SizedBox(
      width: 420,
      child: Form(
        key: _form,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          DropdownButtonFormField<String>(
            initialValue: _assignmentId,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Assigned class & subject'),
            items: widget.assignments.map((item) => DropdownMenuItem(
              value: item.id,
              child: Text('${item.className.isEmpty ? item.classId : item.className} • ${item.subject}',
                overflow: TextOverflow.ellipsis),
            )).toList(),
            onChanged: _saving ? null : (value) {
              if (value != null) setState(() { _assignmentId = value; _coverage=''; });
            },
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _title, maxLength: 100,
            decoration: const InputDecoration(labelText: 'Title *'),
            validator: (value) => value == null || value.trim().isEmpty
                ? 'Enter a title' : null,
          ),
          TextFormField(
            controller: _instructions, maxLength: 1000, maxLines: 4,
            decoration: const InputDecoration(labelText: 'Instructions'),
          ),
          const SizedBox(height: 12),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Due date', style: TextStyle(fontSize: 12)),
            subtitle: Text('${_dueDate.year}-${_dueDate.month.toString().padLeft(2, '0')}-${_dueDate.day.toString().padLeft(2, '0')}'),
            trailing: const Icon(Icons.calendar_month_outlined),
            onTap: _saving ? null : () async {
              final picked = await showDatePicker(
                context: context, initialDate: _dueDate,
                firstDate: DateTime.now().subtract(const Duration(days: 365)),
                lastDate: DateTime.now().add(const Duration(days: 730)),
              );
              if (picked != null && mounted) setState(() => _dueDate = picked);
            },
          ),
          OutlinedButton.icon(onPressed:_saving?null:()async{
            final result=await pickSyllabusCoverage(context,widget.assignments.firstWhere((a)=>a.id==_assignmentId),_dueDate);
            if(result!=null&&mounted)setState(()=>_coverage=result);
          },icon:const Icon(Icons.menu_book_outlined),label:Text(_coverage.isEmpty?'Select syllabus coverage':'Change syllabus coverage')),
          if(_coverage.isNotEmpty)Text(_coverage),
          if (_error != null) Text(_error!, style: TextStyle(
            fontSize: 12, color: Theme.of(context).colorScheme.error)),
        ]),
      ),
    ),
    actions: [
      TextButton(onPressed: _saving ? null : () => Navigator.pop(context, false),
        child: const Text('Cancel')),
      FilledButton(onPressed: _saving ? null : _save,
        child: Text(_saving ? 'Saving…' : 'Create')),
    ],
  );
}

