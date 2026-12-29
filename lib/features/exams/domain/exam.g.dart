// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'exam.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

Exam _$ExamFromJson(Map<String, dynamic> json) => Exam(
  id: json['id'] as String,
  name: json['name'] as String,
  at: DateTime.parse(json['at'] as String),
  endsAt: DateTime.parse(json['endsAt'] as String),
  room: json['room'] as String? ?? '',
  seat: json['seat'] as String? ?? '',
  school: json['school'] == null
      ? null
      : SchoolExamInfo.fromJson(json['school'] as Map<String, dynamic>),
);

Map<String, dynamic> _$ExamToJson(Exam instance) => <String, dynamic>{
  'id': instance.id,
  'name': instance.name,
  'at': instance.at.toIso8601String(),
  'endsAt': instance.endsAt.toIso8601String(),
  'room': instance.room,
  'seat': instance.seat,
  'school': instance.school?.toJson(),
};

SchoolExamInfo _$SchoolExamInfoFromJson(Map<String, dynamic> json) =>
    SchoolExamInfo(
      semesterId: json['semesterId'] as String,
      courseCode: json['courseCode'] as String,
      category: json['category'] as String,
      status: json['status'] as String,
      note: json['note'] as String,
    );

Map<String, dynamic> _$SchoolExamInfoToJson(SchoolExamInfo instance) =>
    <String, dynamic>{
      'semesterId': instance.semesterId,
      'courseCode': instance.courseCode,
      'category': instance.category,
      'status': instance.status,
      'note': instance.note,
    };
