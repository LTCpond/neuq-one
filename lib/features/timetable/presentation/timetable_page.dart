import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/school_reconnect_button.dart';
import '../../../core/auth/school_auth.dart';
import '../../../core/database/school_data.dart';
import '../../../core/storage/local_files.dart';
import '../../../core/storage/settings.dart';
import '../../../core/theme/liquid_glass.dart';
import '../../../core/time/campus_clock.dart';
import '../../../core/widgets/responsive.dart';
import '../../../core/widgets/screen.dart';
import '../../../core/widgets/school_sync_status.dart';
import '../../exams/data/local_exams.dart';
import '../../exams/data/school_exams.dart';
import '../data/local_timetable.dart';
import '../data/schedule_providers.dart';
import '../data/timetable_appearance_preferences.dart';
import '../domain/icalendar.dart';
import '../domain/schedule.dart';
import '../domain/timetable.dart';
import '../domain/timetable_appearance.dart';
import 'course_management_page.dart';
import 'semester_menu.dart';
import 'timetable_date.dart';
import 'timetable_editors.dart';
import 'course_details.dart';
import 'schedule_details.dart';
import 'timetable_settings_page.dart';
import 'week_timetable.dart';

class TimetablePage extends ConsumerStatefulWidget {
  const TimetablePage({super.key, this.widgetCourse, this.widgetDate});

  final ({String id, String request})? widgetCourse;
  final ({DateTime date, String request})? widgetDate;

  @override
  ConsumerState<TimetablePage> createState() => _TimetablePageState();
}

class _TimetablePageState extends ConsumerState<TimetablePage> {
  String? _semesterId;
  int? _week;
  int _termGeneration = 0;
  String? _openedWidgetRequest;
  DateTime? _selectedDate;
  String? _selectedDateSemester;
  final _agendaKey = GlobalKey();

  void _selectDate(DateTime date, {String? semesterId}) {
    setState(() {
      _selectedDate = date;
      _selectedDateSemester = semesterId;
    });
    if (CampusWindow.of(context) != CampusWindow.medium) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final agenda = _agendaKey.currentContext;
      if (mounted && agenda != null) {
        Scrollable.ensureVisible(
          agenda,
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 230),
        );
      }
    });
  }

  void _openWidgetCourse(Timetable? data, TimetableRepository repository) {
    final target = widget.widgetCourse;
    if (target == null ||
        data == null ||
        _openedWidgetRequest == target.request) {
      return;
    }
    final course = data.courses
        .where((course) => course.id == target.id)
        .firstOrNull;
    if (course == null) return;
    final term = data.semesters
        .where((term) => term.id == course.semesterId)
        .firstOrNull;
    if (term == null) return;
    _openedWidgetRequest = target.request;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.widgetCourse == target) {
        showCourseDetails(
          context,
          repository,
          term,
          course,
          localRepository: localCourseStoreOf(repository),
        );
      }
    });
  }

  Future<void> _openManagement(String? semesterId) =>
      Navigator.of(context, rootNavigator: true).push<void>(
        MaterialPageRoute(
          builder: (_) => CourseManagementPage(initialSemesterId: semesterId),
        ),
      );

  Future<void> _export(Semester semester, List<Course> courses) async {
    if (courses.isEmpty) {
      showMessage(context, '此学期暂无课程可导出');
      return;
    }
    try {
      final saved = await saveTextFile(
        'neuq-one-timetable.ics',
        exportIcs(semester, courses, DateTime.now()),
      );
      if (saved && mounted) showMessage(context, '日历文件已保存');
    } catch (_) {
      if (mounted) showMessage(context, '无法保存日历文件，请重试');
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(visibleTimetableProvider);
    final repository = ref.watch(timetableRepositoryProvider);
    _openWidgetCourse(data.asData?.value, repository);
    final terms = data.value?.semesters ?? [];
    final today = ref.watch(timetableDateProvider);
    final window = CampusWindow.of(context);
    final appearance =
        ref.watch(timetableAppearanceProvider).value ??
        TimetableAppearance.defaults;
    final showExams = ref.watch(
      settingsProvider.select(
        (state) => state.value?.showExamsInTimetable ?? true,
      ),
    );
    final events = showExams || window.hasRail
        ? ref.watch(scheduleEventsProvider)
        : null;
    final schedule = showExams ? events : null;
    final conflicts = showExams ? ref.watch(scheduleConflictsProvider) : null;
    final now = showExams ? ref.watch(scheduleClockProvider) : null;
    final semester =
        terms.where((term) => term.id == _semesterId).firstOrNull ??
        currentSemester(terms, today);
    final week = semester == null
        ? 1
        : (_week ?? semester.weekFor(today) ?? 1).clamp(1, semester.weeks);
    final local = semester != null && !isSchoolRecord(semester.id);
    final refreshKey = schoolRefreshProvider(SchoolDataSet.timetable);
    final refresh = ref.watch(refreshKey);
    final sourceReady = ref.watch(schoolDataSourceProvider) != null;
    final restoring = ref.watch(
      schoolConnectionProvider.select(
        (connection) => connection.value == SchoolConnection.restoring,
      ),
    );
    final cache = ref.watch(schoolTimetableCacheProvider);
    // The navigation shell keeps this page mounted under other tabs.
    if (TickerMode.valuesOf(context).enabled &&
        (ModalRoute.isCurrentOf(context) ?? true)) {
      ref.listen(timetableExamRefreshProvider(today), (_, _) {});
    }
    final fetched = cache.value?.fetchedSemesters ?? const <String>{};
    final schoolTerm = semester == null
        ? null
        : (isSchoolRecord(semester.id) ? semester : null);
    final termReady = schoolTerm == null || fetched.contains(schoolTerm.id);
    final termCourses = semester == null
        ? const <Course>[]
        : data.value?.forSemester(semester.id) ?? const <Course>[];
    final hasLocalCourses = termCourses.any(
      (course) => !isSchoolRecord(course.id),
    );
    final termRequest =
        schoolTerm == null ||
            !sourceReady ||
            (termReady && _termGeneration == 0)
        ? null
        : (semesterId: schoolTerm.id, generation: _termGeneration);
    final termRefresh = termRequest == null
        ? null
        : ref.watch(schoolTimetableTermRefreshProvider(termRequest));
    ref
        .watch(schoolTracesProvider)
        .render(
          SchoolDataSet.timetable,
          termRefresh ?? refresh,
          requestTerm: termRequest?.semesterId,
          selected: semester?.id,
          termStart: semester?.start,
          cacheError: cache.hasError || data.hasError,
          loading:
              cache.isLoading || !termReady && termRefresh?.isLoading == true,
          count: termCourses.length,
        );
    final target = widget.widgetDate;
    if (target != null &&
        _openedWidgetRequest != target.request &&
        (data.hasValue || data.hasError) &&
        (!showExams ||
            ref.watch(examsProvider).hasValue ||
            ref.watch(examsProvider).hasError)) {
      _openedWidgetRequest = target.request;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.widgetDate == target) {
          _openDate(calendarDate(target.date), showExams: showExams);
        }
      });
    }

    final agenda = events == null || !window.hasRail
        ? null
        : TimetableAgenda(
            headingKey: _agendaKey,
            date: _selectedDate ?? today,
            today: today,
            events: events,
            semesterId: _selectedDateSemester,
            showExams: showExams,
            now: now,
            conflicts: conflicts,
            onEvent: (event, date) =>
                openScheduleEvent(context, ref, event, date),
          );
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        toolbarHeight:
            88 + (MediaQuery.textScalerOf(context).scale(30) - 30).clamp(0, 36),
        actionsPadding: const EdgeInsets.only(top: 8, right: 13),
        title: WeekMenu(
          semester: semester,
          week: week,
          today: today,
          onChanged: (value) => setState(() => _week = value),
        ),
        actions: [
          if (semester != null) ...[
            SemesterMenu(
              semesters: terms,
              selected: semester,
              onChanged: (id) => setState(() {
                _semesterId = id;
                _week = null;
                _termGeneration = 0;
                _selectedDate = null;
                _selectedDateSemester = null;
              }),
            ),
            const SizedBox(width: 8),
          ],
          if (semester != null || sourceReady)
            LiquidGlassPopupMenuButton<String>(
              tooltip: '课表选项',
              onSelected: (value) {
                switch (value) {
                  case 'today':
                    setState(() {
                      _semesterId = null;
                      _week = null;
                      _termGeneration = 0;
                      _selectedDate = null;
                      _selectedDateSemester = null;
                    });
                  case 'edit':
                    if (semester != null) {
                      editSemester(context, repository, semester);
                    }
                  case 'export':
                    if (semester != null && data.value != null) {
                      _export(semester, data.value!.forSemester(semester.id));
                    }
                  case 'refresh':
                    ref.invalidate(refreshKey);
                  case 'term':
                    if (schoolTerm == null) break;
                    if (termReady) {
                      setState(() => _termGeneration++);
                    } else {
                      ref.invalidate(
                        schoolTimetableTermRefreshProvider((
                          semesterId: schoolTerm.id,
                          generation: _termGeneration,
                        )),
                      );
                    }
                  case 'settings':
                    Navigator.of(context, rootNavigator: true).push<void>(
                      MaterialPageRoute(
                        builder: (_) => const TimetableSettingsPage(),
                      ),
                    );
                  case 'manage':
                    _openManagement(semester?.id);
                  case 'date':
                    _pickDate(today, showExams);
                }
              },
              itemBuilder: (_) => [
                if (semester != null)
                  const PopupMenuItem(value: 'today', child: Text('回到本周')),
                if (local)
                  const PopupMenuItem(value: 'edit', child: Text('编辑当前学期')),
                if (sourceReady && schoolTerm != null)
                  PopupMenuItem(
                    value: 'term',
                    enabled: !(termRefresh?.isLoading ?? false),
                    child: Text(termReady ? '重新读取此学期课表' : '重试读取此学期课表'),
                  )
                else if (sourceReady)
                  PopupMenuItem(
                    value: 'refresh',
                    enabled: !refresh.isLoading,
                    child: const Text('刷新教务课表'),
                  ),
                if (semester != null && (termReady || hasLocalCourses))
                  const PopupMenuItem(
                    value: 'export',
                    child: Text('导出 ICS 日历'),
                  ),
                const PopupMenuDivider(),
                const PopupMenuItem(
                  value: 'manage',
                  child: Row(
                    children: [
                      Icon(Icons.menu_book_outlined, size: 20),
                      SizedBox(width: 10),
                      Text('课程管理'),
                    ],
                  ),
                ),
                const PopupMenuItem(
                  value: 'settings',
                  child: Row(
                    children: [
                      Icon(Icons.settings_outlined, size: 20),
                      SizedBox(width: 10),
                      Text('课表设置'),
                    ],
                  ),
                ),
                const PopupMenuItem(value: 'date', child: Text('按日期查看日程')),
              ],
              child: Builder(
                builder: (context) {
                  final theme = Theme.of(context);
                  final glass = theme.extension<GlassPalette>();
                  return Ink(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: glass != null
                          ? glass.fill(2)
                          : theme.colorScheme.surface,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: glass != null
                            ? Colors.white.withValues(
                                alpha: glass.isDark ? .14 : .42,
                              )
                            : theme.colorScheme.outlineVariant.withValues(
                                alpha: .7,
                              ),
                        width: .75,
                      ),
                    ),
                    child: Icon(
                      Icons.more_vert,
                      color: theme.colorScheme.primary,
                    ),
                  );
                },
              ),
            ),
        ],
      ),
      body: CampusPanes(
        sideWidth: (width) => (width * .25).clamp(205.0, 360.0),
        gap: 4,
        side: window.hasPanes
            ? ListView(
                key: PageStorageKey((
                  'timetable-agenda',
                  _selectedDate ?? today,
                )),
                primary: false,
                padding: EdgeInsets.fromLTRB(
                  0,
                  0,
                  12,
                  12 + MediaQuery.paddingOf(context).bottom,
                ),
                children: [?agenda],
              )
            : null,
        main: ListView(
          key: const PageStorageKey('timetable-scroll'),
          padding: EdgeInsets.fromLTRB(
            6,
            0,
            6,
            24 + MediaQuery.paddingOf(context).bottom,
          ),
          children: [
            if (sourceReady &&
                (refresh.isLoading || (termRefresh?.isLoading ?? false)))
              const LinearProgressIndicator(minHeight: 2),
            if (restoring || refresh.hasError || cache.hasError)
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 4, 8, 10),
                child: SchoolSyncStatus(
                  available: sourceReady,
                  refresh: refresh,
                  syncedAt: cache.value?.syncedAt,
                  label: '教务课表同步',
                  restoring: restoring,
                  cacheError: cache.hasError,
                  reconnect: const SchoolReconnectButton(),
                ),
              ),
            if (schoolTerm != null &&
                termRefresh != null &&
                (termReady || termRefresh.hasError) &&
                (termRefresh.isLoading || termRefresh.hasError))
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 4, 8, 10),
                child: SchoolSyncStatus(
                  available: sourceReady,
                  refresh: termRefresh,
                  syncedAt: cache.value?.syncedAt,
                  label: '读取此学期课表',
                  restoring: restoring,
                  reconnect: const SchoolReconnectButton(),
                ),
              ),
            if (schoolTerm != null && !termReady)
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
                child: _termNotice(
                  schoolTerm,
                  termRefresh,
                  sourceReady: sourceReady,
                ),
              ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (semester != null && data.value != null)
                  WeekTimetable(
                    key: ValueKey((
                      semester.id,
                      semester.start,
                      semester.weeks,
                    )),
                    semester: semester,
                    week: week,
                    today: today,
                    selectedDate: window.hasRail
                        ? _selectedDate ?? today
                        : null,
                    timetable: data.value!,
                    emptyLabel: termCourses.isNotEmpty
                        ? '本周暂无课程'
                        : termReady && !cache.hasError && !data.hasError
                        ? '本学期暂无课程'
                        : null,
                    appearance: appearance,
                    schedule: schedule,
                    conflicts: conflicts,
                    now: now,
                    onWeekChanged: (value) => setState(() => _week = value),
                    onCourse: (course) => showCourseDetails(
                      context,
                      repository,
                      semester,
                      course,
                      localRepository: localCourseStoreOf(repository),
                    ),
                    onExam: (events, date) =>
                        showScheduleExam(context, ref, events, date: date),
                    onDate: (date) => _openDate(
                      date,
                      semesterId: semester.id,
                      showExams: showExams,
                    ),
                  )
                else
                  DataPanel(
                    value: data,
                    retry: () {
                      ref.invalidate(timetableStreamProvider);
                      ref.invalidate(schoolTimetableCacheStreamProvider);
                    },
                    builder: (_) => refresh.hasError || cache.hasError
                        ? const SizedBox.shrink()
                        : StatePanel(
                            refresh.isLoading && sourceReady
                                ? '正在读取课表'
                                : '还没有课表',
                            '打开课表页时会自动读取教务课表。',
                            icon: Icons.calendar_month_outlined,
                          ),
                  ),
                if (window == CampusWindow.medium) ?agenda,
              ],
            ),
            if (schedule != null || window.hasRail) ...[
              if (semester == null)
                TextButton.icon(
                  onPressed: () => _pickDate(today, showExams),
                  icon: const Icon(Icons.calendar_month_outlined),
                  label: const Text('按日期查看日程'),
                ),
              if (schedule != null) _outsideTermExams(schedule, terms),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _pickDate(DateTime today, bool showExams) async {
    final date = await showDatePicker(
      context: context,
      initialDate: today,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100, 12, 31),
    );
    if (!mounted || date == null) return;
    await _openDate(calendarDate(date), showExams: showExams);
  }

  Future<void> _openDate(
    DateTime date, {
    String? semesterId,
    bool showExams = true,
  }) async {
    _selectDate(date, semesterId: semesterId);
    if (CampusWindow.of(context).hasRail) return;
    await showDateSchedule(
      context,
      ref,
      date,
      semesterId: semesterId,
      showExams: showExams,
    );
  }

  Widget _termNotice(
    Semester semester,
    AsyncValue<void>? request, {
    required bool sourceReady,
  }) {
    final loading = request?.isLoading ?? false;
    final failed = request?.hasError ?? false;
    final colors = Theme.of(context).colorScheme;
    final title = !sourceReady
        ? '尚未缓存此学期的教务课程'
        : failed
        ? '暂时无法读取此学期课表'
        : loading
        ? '正在读取「${semester.name}」的教务课程'
        : '此学期的教务课程尚未读取';
    return Card(
      child: ListTile(
        leading: loading
            ? const SizedBox.square(
                dimension: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : Icon(
                failed ? Icons.error_outline : Icons.cloud_off_outlined,
                color: failed ? colors.error : colors.onSurfaceVariant,
              ),
        title: Text(title),
        subtitle: const Text('本地课程仍会显示，读取完成后会合并教务课程。'),
        trailing: sourceReady && failed
            ? OutlinedButton(
                onPressed: () => ref.invalidate(
                  schoolTimetableTermRefreshProvider((
                    semesterId: semester.id,
                    generation: _termGeneration,
                  )),
                ),
                child: const Text('重试'),
              )
            : null,
      ),
    );
  }

  Widget _outsideTermExams(ScheduleEvents schedule, List<Semester> terms) {
    final entries = [
      for (final event in schedule.exams)
        if (!terms.any((term) {
          final week = term.weekFor(event.date);
          // The seven-column grid also displays exams earlier in week one.
          return week != null || mondayOf(event.date) == mondayOf(term.start);
        }))
          (event: event, date: event.date),
    ];
    if (entries.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionTitle(terms.isEmpty ? '考试安排' : '教学周外考试'),
        for (final entry in entries)
          ListTile(
            leading: const Icon(Icons.event_note_outlined),
            title: Text(entry.event.name),
            subtitle: Text(
              '${shortDate(entry.date)} · ${entry.event.timeLabel}',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _openDate(entry.date),
          ),
      ],
    );
  }
}
