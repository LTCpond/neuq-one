import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:neuq_one/core/database/school_data.dart';
import 'package:neuq_one/core/theme/app_theme.dart';
import 'package:neuq_one/core/time/neuq_periods.dart';
import 'package:neuq_one/features/timetable/data/local_timetable.dart';
import 'package:neuq_one/features/timetable/domain/course_colors.dart';
import 'package:neuq_one/features/timetable/domain/local_course.dart';
import 'package:neuq_one/features/timetable/domain/timetable.dart';
import 'package:neuq_one/features/timetable/presentation/course_color_page.dart';
import 'package:neuq_one/features/timetable/presentation/course_management_page.dart';
import 'package:neuq_one/features/timetable/presentation/local_course_editor_page.dart';
import 'package:neuq_one/features/timetable/presentation/timetable_date.dart';

final _term = Semester(
  id: 'local:term',
  name: '2026-2027 秋季学期',
  start: DateTime.utc(2026, 8, 31),
  weeks: 16,
);

Course _course(
  String id, {
  String? name,
  String? groupId,
  String semesterId = 'local:term',
  int weekday = DateTime.monday,
  int startPeriod = 1,
  int endPeriod = 2,
  List<int>? weeks,
  int color = 0,
}) {
  final semesterWeeks = weeks ?? [for (var week = 1; week <= 16; week++) week];
  return Course(
    id: id,
    groupId: groupId,
    semesterId: semesterId,
    name: name ?? id,
    teacher: '老师',
    room: '教室',
    weekday: weekday,
    startMinute: neuqPeriods[startPeriod - 1].start,
    endMinute: neuqPeriods[endPeriod - 1].end,
    weeks: semesterWeeks,
    colorIndex: color,
  );
}

LocalCourse _local(
  String groupId,
  String name, {
  int sessions = 1,
  CourseColor color = const CourseColor.preset(1),
}) => LocalCourse(
  id: groupId,
  semesterId: _term.id,
  name: name,
  color: color,
  sessions: [
    for (var index = 0; index < sessions; index++)
      CourseSession(
        id: '$groupId:$index',
        weekday: index + 1,
        startMinute: neuqPeriods.first.start,
        endMinute: neuqPeriods[1].end,
        weeks: [for (var week = 1; week <= 16; week++) week],
        room: '教室',
        teacher: '老师',
      ),
  ],
);

class _Repo implements TimetableRepository, LocalCourseStore {
  final local = <String, LocalCourse>{};
  final saved = <LocalCourse>[];
  int deletions = 0;

  @override
  Stream<Timetable> watch() => Stream.value(Timetable([_term], const []));

  @override
  Future<void> saveSemester(Semester semester) async {}

  @override
  Future<void> saveCourse(Course course) async {}

  @override
  Future<void> deleteCourse(String id) async {
    deletions++;
  }

  @override
  Future<void> saveLocalCourse(
    LocalCourse course, {
    bool allowConflicts = false,
  }) async {
    saved.add(course);
    local[course.id] = course;
  }

  @override
  Future<void> deleteLocalCourse(String groupId) async {
    deletions++;
    local.remove(groupId);
  }

  @override
  Future<LocalCourse?> findLocalCourse(String groupId) async => local[groupId];
}

void main() {
  testWidgets('课程管理分组教务与本地课程并提供添加入口', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(430, 1000);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final repo = _Repo()
      ..local['local:a'] = _local('local:a', '大学物理', sessions: 2)
      ..local['local:b'] = _local('local:b', '大学物理');
    final timetable = Timetable(
      [_term],
      [
        _course('school:math-1', name: '高等数学', weekday: 1),
        _course('school:math-2', name: '高等数学', weekday: 3),
        _course('local:a:0', name: '大学物理', groupId: 'local:a', weekday: 2),
        _course(
          'local:b:0',
          name: '大学物理',
          groupId: 'local:b',
          weekday: 4,
          color: 3,
        ),
      ],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          visibleTimetableProvider.overrideWithValue(AsyncData(timetable)),
          timetableRepositoryProvider.overrideWithValue(repo),
          timetableDateProvider.overrideWithValue(DateTime.utc(2026, 9, 2)),
          schoolDataSourceProvider.overrideWithValue(null),
          schoolTimetableCacheProvider.overrideWithValue(
            const AsyncData<SchoolCache<Timetable>?>(null),
          ),
        ],
        child: MaterialApp(
          theme: appTheme(Brightness.light),
          home: const CourseManagementPage(initialSemesterId: 'local:term'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('课程管理'), findsOneWidget);
    expect(find.text('教务课程'), findsOneWidget);
    expect(find.text('本地课程'), findsOneWidget);
    expect(find.text('高等数学'), findsOneWidget);
    expect(find.text('大学物理'), findsNWidgets(2));

    await tester.tap(find.text('大学物理').first);
    await tester.pumpAndSettle();
    expect(find.text('编辑课程'), findsOneWidget);
    expect(find.text('大学物理'), findsOneWidget);

    await tester.tap(find.byTooltip('关闭'));
    await tester.pumpAndSettle();
    expect(find.text('课程管理'), findsOneWidget);

    await tester.ensureVisible(find.text('添加本地课程'));
    await tester.tap(find.text('添加本地课程'));
    await tester.pumpAndSettle();
    expect(find.text('添加课程'), findsOneWidget);
  });

  testWidgets('本地课程编辑支持复制时段、选择周数节数并事务保存', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(430, 1000);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final repo = _Repo();
    final draft = _local('local:new', '', sessions: 1);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          visibleTimetableProvider.overrideWithValue(
            AsyncData(Timetable([_term], const [])),
          ),
          timetableRepositoryProvider.overrideWithValue(repo),
        ],
        child: MaterialApp(
          theme: appTheme(Brightness.light),
          home: LocalCourseEditorPage(
            semester: _term,
            repository: repo,
            course: draft,
            isNew: true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextFormField).first, '多时段课程');
    await tester.ensureVisible(find.text('添加上课时段'));
    await tester.tap(find.text('添加上课时段'));
    await tester.pumpAndSettle();
    expect(find.text('时段 2'), findsOneWidget);

    await tester.tap(find.byTooltip('复制时段').first);
    await tester.pumpAndSettle();
    expect(find.text('时段 3'), findsOneWidget);

    await tester.tap(find.text('周数').first);
    await tester.pumpAndSettle();
    expect(find.text('选择教学周'), findsOneWidget);
    await tester.tap(find.text('单周'));
    await tester.pumpAndSettle();
    expect(find.text('第1–16周单周'), findsOneWidget);
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();
    expect(find.text('第1–16周单周'), findsOneWidget);

    await tester.tap(find.text('节数').first);
    await tester.pumpAndSettle();
    expect(find.text('选择上课节次'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('period-start-3')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('period-end-4')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();
    expect(find.textContaining('第3–4节'), findsOneWidget);

    await tester.tap(find.text('课程颜色'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('course-color-auto')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('course-color-preset-5')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('完成'));
    await tester.pumpAndSettle();
    expect(find.text('预设颜色 6'), findsOneWidget);

    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    expect(repo.saved, hasLength(1));
    final saved = repo.saved.single;
    expect(saved.name, '多时段课程');
    expect(saved.sessions, hasLength(3));
    expect(saved.color, const CourseColor.preset(5));
    expect(saved.sessions.first.weeks, [
      for (var week = 1; week <= 15; week += 2) week,
    ]);
    expect(saved.sessions.first.weekday, DateTime.monday);
    expect(saved.sessions.first.startMinute, neuqPeriods[2].start);
    expect(saved.sessions.first.endMinute, neuqPeriods[3].end);
    expect(saved.sessions.last.id, isNull);
    expect(find.text('编辑课程'), findsNothing);
  });

  testWidgets('离开未保存的编辑会二次确认，最后时段不可删除', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(430, 1000);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final repo = _Repo();
    final draft = _local('local:one', '高等数学');

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          visibleTimetableProvider.overrideWithValue(
            AsyncData(Timetable([_term], const [])),
          ),
          timetableRepositoryProvider.overrideWithValue(repo),
        ],
        child: MaterialApp(
          theme: appTheme(Brightness.light),
          home: LocalCourseEditorPage(
            semester: _term,
            repository: repo,
            course: draft,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final deleteButton = tester.widget<IconButton>(
      find
          .ancestor(
            of: find.byIcon(Icons.delete_outline),
            matching: find.byType(IconButton),
          )
          .first,
    );
    expect(deleteButton.onPressed, isNull);

    await tester.enterText(find.byType(TextFormField).first, '修改后的名称');
    await tester.tap(find.byTooltip('关闭'));
    await tester.pumpAndSettle();
    expect(find.text('放弃未保存的修改？'), findsOneWidget);
    await tester.tap(find.text('放弃'));
    await tester.pumpAndSettle();
    expect(find.text('编辑课程'), findsNothing);
    expect(repo.saved, isEmpty);
  });

  testWidgets('保存前提示与教务课程的冲突并允许确认后继续', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(430, 1000);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final repo = _Repo();
    final draft = _local('local:conflict', '', sessions: 1);
    final schoolCourse = _course('school:conflict', name: '高等数学', weekday: 1);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          visibleTimetableProvider.overrideWithValue(
            AsyncData(Timetable([_term], [schoolCourse])),
          ),
          timetableRepositoryProvider.overrideWithValue(repo),
        ],
        child: MaterialApp(
          theme: appTheme(Brightness.light),
          home: LocalCourseEditorPage(
            semester: _term,
            repository: repo,
            course: draft,
            isNew: true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, '冲突课程');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    expect(find.text('课程时间冲突'), findsOneWidget);
    expect(find.text('高等数学'), findsOneWidget);
    expect(find.textContaining('第1–16周'), findsWidgets);
    await tester.tap(find.text('仍然保存'));
    await tester.pumpAndSettle();
    expect(repo.saved, hasLength(1));
    expect(repo.saved.single.name, '冲突课程');
  });

  testWidgets('颜色页通过取色器选择自定义颜色并可切回自动配色', (tester) async {
    CourseColorSelection? result;
    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme(Brightness.light),
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () async {
                  result = await showCourseColorPage(
                    context,
                    title: '课程颜色',
                    initial: const CourseColor.preset(1),
                  );
                },
                child: const Text('打开'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('course-color-custom')));
    await tester.pumpAndSettle();
    expect(find.text('选择颜色'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '112233');
    await tester.pumpAndSettle();
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('完成'));
    await tester.pumpAndSettle();
    expect(result?.color, const CourseColor.custom(0xFF112233));

    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('course-color-auto')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('完成'));
    await tester.pumpAndSettle();
    expect(result?.automatic, isTrue);
  });
}
