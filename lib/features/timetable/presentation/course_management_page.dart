import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../../../core/database/school_data.dart';
import '../../../core/theme/liquid_glass.dart';
import '../../../core/time/neuq_periods.dart';
import '../../../core/widgets/screen.dart';
import '../data/local_timetable.dart';
import '../domain/course_colors.dart';
import '../domain/local_course.dart';
import '../domain/timetable.dart';
import 'course_color_page.dart';
import 'local_course_editor_page.dart';
import 'timetable_date.dart';
import 'timetable_palette.dart';

class CourseManagementPage extends ConsumerStatefulWidget {
  const CourseManagementPage({super.key, this.initialSemesterId});

  final String? initialSemesterId;

  @override
  ConsumerState<CourseManagementPage> createState() =>
      _CourseManagementPageState();
}

class _CourseManagementPageState extends ConsumerState<CourseManagementPage> {
  String? _semesterId;
  int _generation = 0;
  bool _savingColor = false;

  @override
  void initState() {
    super.initState();
    _semesterId = widget.initialSemesterId;
  }

  Future<void> _openEditor(Semester semester, {String? groupId}) async {
    final repository = ref.read(timetableRepositoryProvider);
    final store = localCourseStoreOf(repository);
    LocalCourse? course;
    if (groupId == null) {
      course = LocalCourse(
        id: 'local:${const Uuid().v4()}',
        semesterId: semester.id,
        name: '',
        color: CourseColor.preset(courseColorSeed('')),
        sessions: [
          CourseSession(
            weekday: DateTime.monday,
            startMinute: neuqPeriods.first.start,
            endMinute: neuqPeriods[1].end,
            weeks: [for (var week = 1; week <= semester.weeks; week++) week],
          ),
        ],
      );
    } else if (store != null) {
      course = await store.findLocalCourse(groupId);
    } else {
      final existing = ref
          .read(visibleTimetableProvider)
          .value
          ?.courses
          .where((item) => item.groupId == groupId || item.id == groupId)
          .firstOrNull;
      if (existing != null) {
        course = localCourseFromCourse(existing, id: groupId);
      }
    }
    if (course == null) {
      if (mounted) showMessage(context, '找不到这门本地课程，可能已被删除');
      return;
    }
    if (!mounted) return;
    await Navigator.of(context, rootNavigator: true).push<bool>(
      MaterialPageRoute(
        builder: (_) => LocalCourseEditorPage(
          semester: semester,
          repository: repository,
          course: course!,
          isNew: groupId == null,
        ),
      ),
    );
  }

  Future<void> _openSchoolColor(Semester semester, List<Course> group) async {
    final representative = group.first;
    final subjectKey = courseColorKey(representative);
    final current = courseColorOf(representative);
    final repository = ref.read(schoolDataRepositoryProvider);
    var manual = false;
    try {
      manual = await repository.timetableCourseColorIsManual(
        semesterId: semester.id,
        subjectKey: subjectKey,
        courseIds: group.map((course) => course.id),
      );
    } on Object {
      // Treat an unreadable cache as automatic; saving an explicit color will
      // still surface any storage error.
    }
    if (!mounted) return;
    final selected = await showCourseColorPage(
      context,
      title: '课程颜色',
      initial: manual ? current : null,
      automaticPreview: current,
      previewName: representative.name,
    );
    if (selected == null || !mounted) return;
    if (selected.automatic && !manual) {
      showMessage(context, '当前已是自动配色');
      return;
    }
    setState(() => _savingColor = true);
    try {
      await repository.setTimetableCourseColor(
        semesterId: semester.id,
        subjectKey: subjectKey,
        color: selected.color,
        courseIds: group.map((course) => course.id),
      );
      if (mounted) {
        showMessage(context, selected.automatic ? '已切换为自动配色' : '课程颜色已更新');
      }
    } on FormatException catch (error) {
      if (mounted) showMessage(context, error.message);
    } on Object {
      if (mounted) showMessage(context, '颜色保存失败，请重试');
    } finally {
      if (mounted) setState(() => _savingColor = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final data = ref.watch(visibleTimetableProvider);
    final terms = data.value?.semesters ?? const <Semester>[];
    final today = ref.watch(timetableDateProvider);
    final semester =
        terms.where((term) => term.id == _semesterId).firstOrNull ??
        terms
            .where((term) => term.id == widget.initialSemesterId)
            .firstOrNull ??
        currentSemester(terms, today);
    final sourceReady = ref.watch(schoolDataSourceProvider) != null;
    final cache = ref.watch(schoolTimetableCacheProvider);
    final fetched = cache.value?.fetchedSemesters ?? const <String>{};
    final schoolTerm = semester != null && isSchoolRecord(semester.id)
        ? semester
        : null;
    final termReady = schoolTerm == null || fetched.contains(schoolTerm.id);
    final request = schoolTerm != null && sourceReady && !termReady
        ? (semesterId: schoolTerm.id, generation: _generation)
        : null;
    final termRefresh = request == null
        ? null
        : ref.watch(schoolTimetableTermRefreshProvider(request));

    final courses = semester == null
        ? const <Course>[]
        : data.value?.forSemester(semester.id) ?? const <Course>[];
    final schoolGroups = <String, List<Course>>{};
    final localGroups = <String, List<Course>>{};
    for (final course in courses) {
      if (isSchoolRecord(course.id)) {
        schoolGroups.putIfAbsent(courseColorKey(course), () => []).add(course);
      } else {
        localGroups
            .putIfAbsent(course.groupId ?? course.id, () => [])
            .add(course);
      }
    }
    final schoolEntries = _sortedGroups(schoolGroups);
    final localEntries = _sortedGroups(localGroups);

    return Scaffold(
      appBar: AppBar(
        title: const Text('课程管理'),
        actions: [
          IconButton(
            tooltip: '添加本地课程',
            onPressed: semester == null ? null : () => _openEditor(semester),
            icon: const Icon(Icons.add),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 2, 16, 28),
              children: [
                if (data.isLoading ||
                    _savingColor ||
                    (termRefresh?.isLoading ?? false))
                  const Padding(
                    padding: EdgeInsets.only(bottom: 8),
                    child: LinearProgressIndicator(minHeight: 2),
                  ),
                if (data.hasError && !data.hasValue)
                  StatePanel(
                    '暂时无法读取课表',
                    '本地课程仍然保留在数据库中，请稍后重试。',
                    icon: Icons.error_outline,
                    action: OutlinedButton(
                      onPressed: () {
                        ref.invalidate(timetableProvider);
                        ref.invalidate(schoolTimetableCacheProvider);
                        ref.invalidate(visibleTimetableProvider);
                      },
                      child: const Text('重试'),
                    ),
                  )
                else if (semester == null)
                  StatePanel(
                    '还没有可管理的学期',
                    data.isLoading ? '正在读取学期信息…' : '连接教务或创建本地学期后，可在课表中添加课程。',
                    icon: Icons.calendar_month_outlined,
                  )
                else ...[
                  Card(
                    child: LiquidGlassPopupMenuButton<String>(
                      tooltip: '切换学期',
                      enabled: terms.length > 1,
                      initialValue: semester.id,
                      onSelected: (id) => setState(() {
                        _semesterId = id;
                        _generation++;
                      }),
                      itemBuilder: (context) => [
                        for (final term in terms)
                          CheckedPopupMenuItem(
                            value: term.id,
                            checked: term.id == semester.id,
                            child: Text(term.name),
                          ),
                      ],
                      child: ListTile(
                        leading: Icon(
                          Icons.history_edu_outlined,
                          color: colors.primary,
                        ),
                        title: Text(
                          semester.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleMedium,
                        ),
                        subtitle: Text(
                          isSchoolRecord(semester.id)
                              ? '教务学期 · 切换后管理该学期的课程'
                              : '本地学期 · 切换后管理该学期的课程',
                        ),
                        trailing: terms.length > 1
                            ? const Icon(Icons.expand_more)
                            : null,
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  _SectionHeading(
                    title: '教务课程',
                    caption: schoolEntries.isEmpty
                        ? null
                        : '${schoolEntries.length} 门',
                  ),
                  const SizedBox(height: 8),
                  Card(
                    child: schoolTerm != null && !termReady
                        ? _TermLoading(
                            sourceReady: sourceReady,
                            refresh: termRefresh,
                            term: schoolTerm,
                            onRetry: () => setState(() => _generation++),
                          )
                        : schoolEntries.isEmpty
                        ? _EmptyRow(
                            icon: Icons.school_outlined,
                            text: sourceReady ? '此学期暂无教务课程' : '连接教务后可查看教务课程',
                            hint: sourceReady
                                ? '同步教务课表后，课程会显示在这里。'
                                : '教务课程需要在登录状态下读取。',
                          )
                        : Column(
                            children: [
                              for (final (index, entry)
                                  in schoolEntries.indexed) ...[
                                _CourseGroupTile(
                                  name: entry.value.first.name,
                                  courses: entry.value,
                                  semester: semester,
                                  school: true,
                                  onTap: termReady
                                      ? () => _openSchoolColor(
                                          semester,
                                          entry.value,
                                        )
                                      : null,
                                ),
                                if (index != schoolEntries.length - 1)
                                  const Divider(
                                    height: 1,
                                    indent: 16,
                                    endIndent: 16,
                                  ),
                              ],
                            ],
                          ),
                  ),
                  const SizedBox(height: 20),
                  _SectionHeading(
                    title: '本地课程',
                    caption: localEntries.isEmpty
                        ? null
                        : '${localEntries.length} 门',
                  ),
                  const SizedBox(height: 8),
                  Card(
                    child: Column(
                      children: [
                        if (localEntries.isEmpty)
                          const _EmptyRow(
                            icon: Icons.note_add_outlined,
                            text: '还没有本地课程',
                            hint: '本地课程只保存在本机，不会同步到教务系统。',
                          )
                        else
                          for (final entry in localEntries) ...[
                            _CourseGroupTile(
                              name: entry.value.first.name,
                              courses: entry.value,
                              semester: semester,
                              school: false,
                              onTap: () =>
                                  _openEditor(semester, groupId: entry.key),
                            ),
                            const Divider(height: 1, indent: 16, endIndent: 16),
                          ],
                        ListTile(
                          leading: CircleAvatar(
                            backgroundColor: colors.primaryContainer,
                            foregroundColor: colors.onPrimaryContainer,
                            child: const Icon(Icons.add, size: 20),
                          ),
                          title: const Text('添加本地课程'),
                          subtitle: const Text('一门课程可设置多个上课时段'),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => _openEditor(semester),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    '本地课程与自定义颜色只保存在本机，不会上传第三方服务器，也不会改动学校教务系统。',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                      height: 1.5,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<MapEntry<String, List<Course>>> _sortedGroups(
    Map<String, List<Course>> groups,
  ) {
    final entries = groups.entries.toList();
    for (final entry in entries) {
      entry.value.sort((a, b) {
        final byDay = a.weekday.compareTo(b.weekday);
        if (byDay != 0) return byDay;
        return a.startMinute.compareTo(b.startMinute);
      });
    }
    entries.sort((a, b) => a.value.first.name.compareTo(b.value.first.name));
    return entries;
  }
}

class _SectionHeading extends StatelessWidget {
  const _SectionHeading({required this.title, this.caption});

  final String title;
  final String? caption;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(left: 2),
    child: Row(
      children: [
        Expanded(
          child: Text(
            title,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
          ),
        ),
        if (caption case final value?)
          Text(
            value,
            style: TextStyle(
              fontSize: 11,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
      ],
    ),
  );
}

class _CourseGroupTile extends StatelessWidget {
  const _CourseGroupTile({
    required this.name,
    required this.courses,
    required this.semester,
    required this.school,
    required this.onTap,
  });

  final String name;
  final List<Course> courses;
  final Semester semester;
  final bool school;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final (background, foreground) = courseBlockColorsOf(
      context,
      courseColorOf(courses.first),
    );
    final summary = [
      for (final course in courses)
        '${courseSessionLabel(course, semesterWeeks: semester.weeks)}'
            '${course.room.isEmpty ? '' : ' · ${course.room}'}',
    ].join('\n');
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 40,
              height: 42,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: background,
                borderRadius: BorderRadius.circular(11),
              ),
              child: Icon(
                school ? Icons.school_outlined : Icons.menu_book_outlined,
                size: 20,
                color: foreground,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleMedium,
                  ),
                  const SizedBox(height: 3),
                  Text(
                    summary,
                    maxLines: courses.length <= 2 ? 4 : 6,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.45,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            if (onTap != null)
              Padding(
                padding: const EdgeInsets.only(left: 6, top: 9),
                child: Icon(
                  school ? Icons.palette_outlined : Icons.chevron_right,
                  size: 20,
                  color: colors.onSurfaceVariant,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _EmptyRow extends StatelessWidget {
  const _EmptyRow({required this.icon, required this.text, required this.hint});

  final IconData icon;
  final String text;
  final String hint;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 22, color: colors.onSurfaceVariant),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(text, style: theme.textTheme.titleSmall),
                const SizedBox(height: 3),
                Text(
                  hint,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                    height: 1.45,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _TermLoading extends StatelessWidget {
  const _TermLoading({
    required this.sourceReady,
    required this.refresh,
    required this.term,
    required this.onRetry,
  });

  final bool sourceReady;
  final AsyncValue<void>? refresh;
  final Semester term;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    if (!sourceReady) {
      return const _EmptyRow(
        icon: Icons.cloud_off_outlined,
        text: '尚未缓存此学期课表',
        hint: '连接教务后可读取该学期的课程安排。',
      );
    }
    if (refresh?.hasError ?? false) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _EmptyRow(
            icon: Icons.error_outline,
            text: '暂时无法读取此学期课表',
            hint: '已缓存的学期不受影响，可稍后重试。',
          ),
          Align(
            alignment: Alignment.centerRight,
            child: Padding(
              padding: const EdgeInsets.only(right: 16, bottom: 12),
              child: OutlinedButton(
                onPressed: onRetry,
                child: const Text('重试'),
              ),
            ),
          ),
        ],
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
      child: Row(
        children: [
          const SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              '正在读取「${term.name}」的课表…',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ),
        ],
      ),
    );
  }
}
