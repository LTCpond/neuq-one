import 'package:json_annotation/json_annotation.dart';

import '../../../core/time/campus_clock.dart';
import '../../timetable/domain/timetable.dart';

part 'exam.g.dart';

const examTimeError = '结束时间需晚于开始时间';

/// Exams start and end on the same campus calendar day, and the end must be
/// strictly later than the start.
String? examTimeValidation(DateTime start, DateTime end) {
  final startDay = calendarDate(start.toUtc().add(campusOffset));
  final endDay = calendarDate(end.toUtc().add(campusOffset));
  return startDay == endDay && end.isAfter(start) ? null : examTimeError;
}

/// Instants are stored in UTC and rendered in campus time.
@JsonSerializable(explicitToJson: true)
class Exam {
  const Exam({
    required this.id,
    required this.name,
    required this.at,
    required this.endsAt,
    this.room = '',
    this.seat = '',
    this.school,
  });

  factory Exam.fromJson(Map<String, dynamic> json) => _$ExamFromJson(json);
  Map<String, dynamic> toJson() => _$ExamToJson(this);

  final String id;
  final String name;
  final DateTime at;
  final DateTime endsAt;
  final String room;
  final String seat;
  final SchoolExamInfo? school;

  DateTime get campusStart => at.toUtc().add(campusOffset);
  DateTime get campusEnd => endsAt.toUtc().add(campusOffset);
  DateTime get campusDate => calendarDate(campusStart);

  bool isFinishedAt(DateTime now) => !now.isBefore(campusEnd);

  String get campusTimeRange =>
      '${clockLabel(campusStart.hour * 60 + campusStart.minute)}'
      '–${clockLabel(campusEnd.hour * 60 + campusEnd.minute)}';
}

@JsonSerializable()
class SchoolExamInfo {
  const SchoolExamInfo({
    required this.semesterId,
    required this.courseCode,
    required this.category,
    required this.status,
    required this.note,
  });

  final String semesterId;
  final String courseCode;
  final String category;
  final String status;
  final String note;

  factory SchoolExamInfo.fromJson(Map<String, dynamic> json) =>
      _$SchoolExamInfoFromJson(json);
  Map<String, dynamic> toJson() => _$SchoolExamInfoToJson(this);
}

abstract interface class SchoolExamSource {
  Future<List<Semester>> fetchExamSemesters();
  Future<List<Exam>> fetchExams(String semesterId);
}

abstract interface class ExamRepository {
  Stream<List<Exam>> watch();
  Future<void> save(Exam exam);
  Future<void> delete(String id);
}
