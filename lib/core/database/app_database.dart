import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../auth/school_auth.dart';

part 'app_database.g.dart';

@DataClassName('SemesterRow')
class SemesterRows extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  DateTimeColumn get start => dateTime()();
  IntColumn get weeks => integer()();
  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('CourseRow')
class CourseRows extends Table {
  TextColumn get id => text()();
  TextColumn get groupId => text()();
  // Local courses may belong to a school semester, so this is intentionally not
  // a foreign key. The repository validates the referenced term instead.
  TextColumn get semesterId => text()();
  TextColumn get name => text()();
  TextColumn get teacher => text()();
  TextColumn get room => text()();
  IntColumn get weekday => integer()();
  IntColumn get startMinute => integer()();
  IntColumn get endMinute => integer()();
  TextColumn get weeks => text()();
  IntColumn get colorIndex => integer()();
  IntColumn get customColor => integer().nullable()();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('GradeRow')
class GradeRows extends Table {
  TextColumn get id => text()();
  TextColumn get semesterId => text().references(SemesterRows, #id)();
  TextColumn get name => text()();
  RealColumn get credit => real()();
  RealColumn get score => real()();
  TextColumn get kind => text()();
  BoolColumn get demo => boolean()();
  TextColumn get format => text().withDefault(const Constant('numeric'))();
  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('ExamRow')
class ExamRows extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  DateTimeColumn get at => dateTime()();
  DateTimeColumn get endsAt => dateTime()();
  TextColumn get room => text()();
  TextColumn get seat => text().withDefault(const Constant(''))();
  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('SchoolCacheRow')
class SchoolCacheRows extends Table {
  TextColumn get id => text()();
  TextColumn get payload => text()();
  DateTimeColumn get syncedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

@DriftDatabase(
  tables: [SemesterRows, CourseRows, GradeRows, ExamRows, SchoolCacheRows],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor, String name = 'neuq_one'])
    : super(executor ?? driftDatabase(name: name));

  @override
  int get schemaVersion => 5;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onUpgrade: (migrator, from, to) async {
      if (from < 2) {
        await transaction(() async {
          await migrator.addColumn(gradeRows, gradeRows.format);
          await migrator.createTable(schoolCacheRows);
        });
      }
      if (from < 3) {
        final examTables = await customSelect(
          "SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'exam_rows'",
        ).get();
        if (examTables.isEmpty) {
          await migrator.createTable(examRows);
        } else {
          // Older versions only stored the start instant. Existing local exams
          // keep their start time and receive a one-hour default duration.
          await customStatement(
            'ALTER TABLE exam_rows ADD COLUMN ends_at INTEGER NOT NULL DEFAULT 0',
          );
          await customStatement(
            'UPDATE exam_rows SET ends_at = at + 3600 WHERE ends_at = 0',
          );
        }
      }
      if (from < 4) {
        final courseTables = await customSelect(
          "SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'course_rows'",
        ).get();
        if (courseTables.isNotEmpty) {
          // Local courses gain a group id, an optional custom color and a slot
          // order. The table is rebuilt without the semester foreign key so a
          // local course can reference a cached school term as well.
          await migrator.alterTable(
            TableMigration(
              courseRows,
              newColumns: [
                courseRows.groupId,
                courseRows.customColor,
                courseRows.sortOrder,
              ],
              columnTransformer: {courseRows.groupId: courseRows.id},
            ),
          );
        } else {
          // A partially initialized database may not have the table yet.
          await migrator.createTable(courseRows);
        }
      }
      if (from < 5) {
        // Upgrades from early versions may already have created the latest table.
        final columns = await customSelect('PRAGMA table_info(exam_rows)')
            .get();
        if (columns.isEmpty) {
          await migrator.createTable(examRows);
        } else if (!columns.any(
          (column) => column.read<String>('name') == 'seat',
        )) {
          await migrator.addColumn(examRows, examRows.seat);
        }
      }
    },
    beforeOpen: (details) async => customStatement('PRAGMA foreign_keys = ON'),
  );
}

/// Opens the account-scoped database for the verified school subject.
///
/// Guest mode deliberately has no SchoolSession: account-only pages are gated
/// before they read this provider, so a missing subject must never fall back to
/// another account's database. Keeping the guard makes an accidental read fail
/// loudly instead of exposing cached private data.
final databaseProvider = Provider<AppDatabase>((ref) {
  final subject = ref.watch(
    schoolSessionProvider.select((value) => value.asData?.value?.subject),
  );
  if (subject == null || subject.trim().isEmpty) {
    throw StateError('缺少学校会话，无法打开账号数据库');
  }
  final account = const Uuid().v5(Namespace.url.value, 'neuq-one:$subject');
  final database = AppDatabase(null, 'neuq_one_$account');
  ref.onDispose(database.close);
  return database;
});
