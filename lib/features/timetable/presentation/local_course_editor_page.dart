import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../../../core/theme/liquid_glass.dart';
import '../../../core/time/campus_clock.dart';
import '../../../core/time/neuq_periods.dart';
import '../../../core/widgets/editor.dart';
import '../../../core/widgets/screen.dart';
import '../data/local_timetable.dart';
import '../domain/course_colors.dart';
import '../domain/local_course.dart';
import '../domain/timetable.dart';
import 'course_color_page.dart';
import 'period_picker_sheet.dart';
import 'timetable_palette.dart';
import 'week_picker_sheet.dart';

class LocalCourseEditorPage extends ConsumerStatefulWidget {
  const LocalCourseEditorPage({
    super.key,
    required this.semester,
    required this.repository,
    required this.course,
    this.isNew = false,
  });

  final Semester semester;
  final TimetableRepository repository;
  final LocalCourse course;
  final bool isNew;

  @override
  ConsumerState<LocalCourseEditorPage> createState() =>
      _LocalCourseEditorPageState();
}

class _LocalCourseEditorPageState extends ConsumerState<LocalCourseEditorPage> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final List<_SessionDraft> _sessions;
  late final String _initialSignature;
  CourseColor? _color;
  String? _error;
  bool _dirty = false;
  bool _saving = false;
  bool _saved = false;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: widget.course.name);
    _sessions = [
      for (final session in widget.course.sessions)
        _SessionDraft.fromSession(session),
    ];
    if (_sessions.isEmpty) _sessions.add(_newSession());
    _color = widget.isNew ? null : widget.course.color;
    _initialSignature = _signature();
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  _SessionDraft _newSession() => _SessionDraft(
    key: const Uuid().v4(),
    weekday: DateTime.monday,
    startPeriod: 1,
    endPeriod: 2,
    weeks: _fullWeeks,
    room: '',
    teacher: '',
  );

  List<int> get _fullWeeks => [
    for (var week = 1; week <= widget.semester.weeks; week++) week,
  ];

  String _signature() => jsonEncode([
    _name.text.trim(),
    _color?.value,
    _color?.isCustom ?? false,
    for (final session in _sessions)
      [
        session.id,
        session.weekday,
        session.startPeriod,
        session.endPeriod,
        session.weeks,
        session.room.trim(),
        session.teacher.trim(),
      ],
  ]);

  void _refreshDirty() {
    final dirty = _signature() != _initialSignature;
    setState(() => _dirty = dirty);
  }

  CourseColor _automaticColor(Timetable? timetable) => automaticCourseColor(
    timetable: timetable ?? Timetable([widget.semester], const []),
    semesterId: widget.semester.id,
    weekdays: _sessions.map((session) => session.weekday),
    weeks: _sessions.expand((session) => session.weeks).toSet(),
    excludeGroupId: widget.course.id,
    seed: _name.text.trim(),
  );

  Future<void> _pickWeeks(int index) async {
    final session = _sessions[index];
    final picked = await showWeekPicker(
      context,
      weeks: widget.semester.weeks,
      selected: session.weeks,
    );
    if (picked == null || !mounted) return;
    setState(() => session.weeks = picked);
    _refreshDirty();
  }

  Future<void> _pickPeriods(int index) async {
    final session = _sessions[index];
    final picked = await showPeriodPicker(
      context,
      weekday: session.weekday,
      startPeriod: session.startPeriod,
      endPeriod: session.endPeriod,
    );
    if (picked == null || !mounted) return;
    setState(() {
      session
        ..weekday = picked.weekday
        ..startPeriod = picked.startPeriod
        ..endPeriod = picked.endPeriod;
    });
    _refreshDirty();
  }

  Future<void> _pickColor() async {
    final picked = await showCourseColorPage(
      context,
      title: '课程颜色',
      initial: _color,
      automaticPreview: _automaticColor(
        ref.read(visibleTimetableProvider).value,
      ),
      previewName: _name.text.trim().isEmpty ? '课程名称' : _name.text.trim(),
    );
    if (picked == null || !mounted) return;
    setState(() => _color = picked.color);
    _refreshDirty();
  }

  void _copySession(int index) {
    setState(() {
      _sessions.insert(index + 1, _sessions[index].copy());
    });
    _refreshDirty();
  }

  void _removeSession(int index) {
    if (_sessions.length == 1) {
      showMessage(context, '至少保留一个上课时段');
      return;
    }
    setState(() => _sessions.removeAt(index));
    _refreshDirty();
  }

  void _addSession() {
    setState(() => _sessions.add(_newSession()));
    _refreshDirty();
  }

  LocalCourse _draftCourse() {
    final timetable = ref.read(visibleTimetableProvider).value;
    final color = _color ?? _automaticColor(timetable);
    return LocalCourse(
      id: widget.course.id,
      semesterId: widget.semester.id,
      name: _name.text.trim(),
      color: color,
      sessions: [
        for (final session in _sessions)
          CourseSession(
            id: session.id,
            weekday: session.weekday,
            startMinute: neuqPeriods[session.startPeriod - 1].start,
            endMinute: neuqPeriods[session.endPeriod - 1].end,
            weeks: session.weeks.toSet().toList()..sort(),
            room: session.room.trim(),
            teacher: session.teacher.trim(),
          ),
      ],
    );
  }

  Future<bool> _confirmConflicts(List<CourseConflict> conflicts) async =>
      await showDialog<bool>(
        context: context,
        barrierColor: glassModalBarrierColor(context),
        builder: (context) {
          final colors = Theme.of(context).colorScheme;
          return LiquidGlassDialog(
            title: const Text('课程时间冲突'),
            content: SizedBox(
              width: 420,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '以下课程与当前时段存在重叠，仍可保存。重叠课程会在课表中并排显示。',
                      style: TextStyle(
                        color: colors.onSurfaceVariant,
                        height: 1.45,
                      ),
                    ),
                    const SizedBox(height: 10),
                    for (final conflict in conflicts.take(8))
                      ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(
                          Icons.warning_amber_rounded,
                          color: colors.error,
                          size: 20,
                        ),
                        title: Text(conflict.existing.name),
                        subtitle: Text(
                          conflict.describe(
                            semesterWeeks: widget.semester.weeks,
                          ),
                        ),
                      ),
                    if (conflicts.length > 8)
                      Text('另有 ${conflicts.length - 8} 处冲突'),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('仍然保存'),
              ),
            ],
          );
        },
      ) ??
      false;

  Future<void> _save() async {
    if (_saving) return;
    if (!_form.currentState!.validate()) return;
    _form.currentState!.save();
    final course = _draftCourse();
    final merged = ref.read(visibleTimetableProvider).value;
    var allowConflicts = false;
    if (merged != null) {
      final conflicts = findCourseConflicts(
        course: course,
        semester: widget.semester,
        timetable: merged,
      );
      if (conflicts.isNotEmpty) {
        if (!await _confirmConflicts(conflicts) || !mounted) return;
        allowConflicts = true;
      }
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final store = localCourseStoreOf(widget.repository);
      if (store != null) {
        try {
          await store.saveLocalCourse(course, allowConflicts: allowConflicts);
        } on CourseConflictException catch (error) {
          if (!mounted) return;
          setState(() => _saving = false);
          if (!await _confirmConflicts(error.conflicts) || !mounted) return;
          setState(() => _saving = true);
          await store.saveLocalCourse(course, allowConflicts: true);
        }
      } else {
        for (final row in course.toCourses()) {
          await widget.repository.saveCourse(row);
        }
      }
      if (!mounted) return;
      setState(() {
        _saved = true;
        _saving = false;
      });
      Navigator.pop(context, true);
    } on FormatException catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.message;
        _saving = false;
      });
    } on Object {
      if (!mounted) return;
      setState(() {
        _error = '保存失败，请重试。';
        _saving = false;
      });
    }
  }

  Future<void> _delete() async {
    if (_saving) return;
    final confirmed = await confirmAction(
      context,
      '删除课程？',
      '将删除「${_name.text.trim()}」及全部 ${_sessions.length} 个上课时段，且无法恢复。',
    );
    if (!confirmed || !mounted) return;
    setState(() => _saving = true);
    try {
      final store = localCourseStoreOf(widget.repository);
      if (store != null) {
        await store.deleteLocalCourse(widget.course.id);
      } else {
        for (final session in _sessions) {
          final id = session.id;
          if (id != null) await widget.repository.deleteCourse(id);
        }
      }
      if (!mounted) return;
      setState(() {
        _saved = true;
        _saving = false;
      });
      Navigator.pop(context, true);
    } on Object {
      if (!mounted) return;
      setState(() {
        _error = '删除失败，请重试。';
        _saving = false;
      });
    }
  }

  Future<void> _close() async {
    if (_saving) return;
    if (!_dirty) {
      Navigator.pop(context);
      return;
    }
    final discard = await confirmAction(
      context,
      '放弃未保存的修改？',
      '返回后本次编辑的内容将不会保留。',
      label: '放弃',
    );
    if (discard && mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final effective =
        _color ?? _automaticColor(ref.watch(visibleTimetableProvider).value);
    final (swatch, swatchText) = courseBlockColorsOf(context, effective);
    return PopScope(
      canPop: (!_dirty || _saved) && !_saving,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop || _saving || _saved) return;
        final discard = await confirmAction(
          context,
          '放弃未保存的修改？',
          '返回后本次编辑的内容将不会保留。',
          label: '放弃',
        );
        if (discard && context.mounted) Navigator.pop(context);
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            tooltip: '关闭',
            onPressed: _saving ? null : _close,
            icon: const Icon(Icons.close),
          ),
          title: Text(widget.isNew ? '添加课程' : '编辑课程'),
          actions: [
            TextButton(
              onPressed: _saving ? null : _save,
              child: Text(_saving ? '保存中…' : '保存'),
            ),
            const SizedBox(width: 8),
          ],
        ),
        body: SafeArea(
          top: false,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: Form(
                key: _form,
                child: ListView(
                  padding: EdgeInsets.fromLTRB(
                    16,
                    4,
                    16,
                    MediaQuery.viewInsetsOf(context).bottom + 32,
                  ),
                  children: [
                    if (_error case final error?) ...[
                      Card(
                        color: colors.errorContainer,
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Row(
                            children: [
                              Icon(
                                Icons.error_outline,
                                color: colors.onErrorContainer,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  error,
                                  style: TextStyle(
                                    color: colors.onErrorContainer,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],
                    _EditorCard(
                      title: '基础信息',
                      child: Column(
                        children: [
                          TextFormField(
                            controller: _name,
                            autofocus: widget.isNew,
                            maxLength: 80,
                            textInputAction: TextInputAction.next,
                            decoration: const InputDecoration(
                              labelText: '课程名称',
                              hintText: '例如 高等数学',
                            ),
                            validator: (value) =>
                                (value ?? '').trim().isEmpty ? '请输入课程名称' : null,
                            onChanged: (_) => _refreshDirty(),
                          ),
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: Container(
                              width: 42,
                              height: 42,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: swatch,
                                borderRadius: BorderRadius.circular(11),
                              ),
                              child: Icon(
                                Icons.palette_outlined,
                                size: 20,
                                color: swatchText,
                              ),
                            ),
                            title: const Text('课程颜色'),
                            subtitle: Text(
                              _color == null
                                  ? '自动配色 · 尽量避免同一天颜色重复'
                                  : _color!.isCustom
                                  ? '自定义颜色'
                                  : '预设颜色 ${_color!.presetIndex! + 1}',
                            ),
                            trailing: const Icon(Icons.chevron_right),
                            onTap: _pickColor,
                          ),
                          const Divider(height: 1),
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(
                              Icons.history_edu_outlined,
                              color: colors.onSurfaceVariant,
                            ),
                            title: const Text('所属学期'),
                            subtitle: Text(widget.semester.name),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    _EditorCard(
                      title: '上课时段',
                      caption: '${_sessions.length} 个时段',
                      child: Column(
                        children: [
                          for (final (index, session) in _sessions.indexed) ...[
                            _SessionCard(
                              index: index,
                              session: session,
                              semesterWeeks: widget.semester.weeks,
                              onCopy: () => _copySession(index),
                              onDelete: _sessions.length == 1
                                  ? null
                                  : () => _removeSession(index),
                              onWeeks: () => _pickWeeks(index),
                              onPeriods: () => _pickPeriods(index),
                              onRoomChanged: (value) {
                                session.room = value;
                                _refreshDirty();
                              },
                              onTeacherChanged: (value) {
                                session.teacher = value;
                                _refreshDirty();
                              },
                            ),
                            const SizedBox(height: 10),
                          ],
                          SizedBox(
                            width: double.infinity,
                            child: OutlinedButton.icon(
                              onPressed: _addSession,
                              icon: const Icon(Icons.add),
                              label: const Text('添加上课时段'),
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (!widget.isNew) ...[
                      const SizedBox(height: 16),
                      Center(
                        child: TextButton.icon(
                          onPressed: _saving ? null : _delete,
                          style: TextButton.styleFrom(
                            foregroundColor: colors.error,
                          ),
                          icon: const Icon(Icons.delete_outline),
                          label: const Text('删除课程'),
                        ),
                      ),
                    ],
                    const SizedBox(height: 8),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SessionDraft {
  _SessionDraft({
    required this.key,
    this.id,
    required this.weekday,
    required this.startPeriod,
    required this.endPeriod,
    required this.weeks,
    required this.room,
    required this.teacher,
  });

  factory _SessionDraft.fromSession(CourseSession session) {
    final start =
        periodAtStart(session.startMinute) ?? _startPeriod(session.startMinute);
    final end = periodAtEnd(session.endMinute) ?? _endPeriod(session.endMinute);
    return _SessionDraft(
      key: const Uuid().v4(),
      id: session.id,
      weekday: session.weekday.clamp(1, 7),
      startPeriod: start,
      endPeriod: end < start ? start : end,
      weeks: session.weeks,
      room: session.room,
      teacher: session.teacher,
    );
  }

  final String key;
  final String? id;
  int weekday;
  int startPeriod;
  int endPeriod;
  List<int> weeks;
  String room;
  String teacher;

  _SessionDraft copy() => _SessionDraft(
    key: const Uuid().v4(),
    weekday: weekday,
    startPeriod: startPeriod,
    endPeriod: endPeriod,
    weeks: [...weeks],
    room: room,
    teacher: teacher,
  );

  static int _startPeriod(int minute) {
    for (var index = 0; index < neuqPeriods.length; index++) {
      if (neuqPeriods[index].start >= minute) return index + 1;
    }
    return neuqPeriods.length;
  }

  static int _endPeriod(int minute) {
    for (var index = 0; index < neuqPeriods.length; index++) {
      if (neuqPeriods[index].end >= minute) return index + 1;
    }
    return neuqPeriods.length;
  }
}

class _EditorCard extends StatelessWidget {
  const _EditorCard({required this.title, required this.child, this.caption});

  final String title;
  final String? caption;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(title, style: theme.textTheme.titleMedium),
                ),
                if (caption case final value?)
                  Text(
                    value,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            child,
          ],
        ),
      ),
    );
  }
}

class _SessionCard extends StatelessWidget {
  const _SessionCard({
    required this.index,
    required this.session,
    required this.semesterWeeks,
    required this.onCopy,
    required this.onDelete,
    required this.onWeeks,
    required this.onPeriods,
    required this.onRoomChanged,
    required this.onTeacherChanged,
  });

  final int index;
  final _SessionDraft session;
  final int semesterWeeks;
  final VoidCallback onCopy;
  final VoidCallback? onDelete;
  final VoidCallback onWeeks;
  final VoidCallback onPeriods;
  final ValueChanged<String> onRoomChanged;
  final ValueChanged<String> onTeacherChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final start = neuqPeriods[session.startPeriod - 1];
    final end = neuqPeriods[session.endPeriod - 1];
    return Material(
      color: colors.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: colors.outlineVariant.withValues(alpha: .8)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 8, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(left: 2),
                    child: Text(
                      '时段 ${index + 1}',
                      style: theme.textTheme.labelLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: '复制时段',
                  visualDensity: VisualDensity.compact,
                  onPressed: onCopy,
                  icon: const Icon(Icons.copy_all_outlined, size: 20),
                ),
                IconButton(
                  tooltip: '删除时段',
                  visualDensity: VisualDensity.compact,
                  onPressed: onDelete,
                  icon: const Icon(Icons.delete_outline, size: 20),
                ),
              ],
            ),
            const Divider(height: 1),
            ListTile(
              dense: true,
              contentPadding: const EdgeInsets.symmetric(horizontal: 2),
              leading: Icon(Icons.date_range_outlined, color: colors.primary),
              title: const Text('周数'),
              subtitle: Text(
                formatWeeks(session.weeks, semesterWeeks: semesterWeeks),
              ),
              trailing: const Icon(Icons.chevron_right, size: 20),
              onTap: onWeeks,
            ),
            const Divider(height: 1),
            ListTile(
              dense: true,
              contentPadding: const EdgeInsets.symmetric(horizontal: 2),
              leading: Icon(Icons.schedule_outlined, color: colors.primary),
              title: const Text('节数'),
              subtitle: Text(
                '${weekdayLabel(session.weekday)} '
                '${periodRangeLabel(session.startPeriod, session.endPeriod)} · '
                '${clockLabel(start.start)}–${clockLabel(end.end)}',
              ),
              trailing: const Icon(Icons.chevron_right, size: 20),
              onTap: onPeriods,
            ),
            const SizedBox(height: 4),
            LayoutBuilder(
              builder: (context, constraints) {
                final room = TextFormField(
                  key: ValueKey('${session.key}-room'),
                  initialValue: session.room,
                  maxLength: 60,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: '教室（选填）',
                    counterText: '',
                    isDense: true,
                  ),
                  onChanged: onRoomChanged,
                );
                final teacher = TextFormField(
                  key: ValueKey('${session.key}-teacher'),
                  initialValue: session.teacher,
                  maxLength: 60,
                  decoration: const InputDecoration(
                    labelText: '老师（选填）',
                    counterText: '',
                    isDense: true,
                  ),
                  onChanged: onTeacherChanged,
                );
                if (constraints.maxWidth < 430) {
                  return Column(
                    children: [room, const SizedBox(height: 8), teacher],
                  );
                }
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: room),
                    const SizedBox(width: 8),
                    Expanded(child: teacher),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}
