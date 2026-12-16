import 'package:equatable/equatable.dart';

import '../../../core/api/api_result.dart';

double _number(Object? value) => (value as num? ?? 0).toDouble();

double? _numberOrNull(Object? value) => (value as num?)?.toDouble();

List<T> _list<T>(Object? data, T Function(Map<String, dynamic>) decode) =>
    (data as List<Object?>? ?? const []).cast<Map<String, dynamic>>().map(decode).toList(growable: false);

/// How well a group of questions went (server rules, D32: needs work below 50 %, strong from 80 %, rated from 3 questions).
enum PerformanceLevel {
  notEnoughData,
  needsWork,
  developing,
  strong;

  static PerformanceLevel fromName(String? name) => switch (name) {
    'NeedsWork' => needsWork,
    'Developing' => developing,
    'Strong' => strong,
    _ => notEnoughData,
  };
}

/// What a group stands for: a topic, or for questions without one, their unit, their lesson, or nothing.
enum PerformanceGroupKind {
  topic,
  unit,
  lesson,
  untagged;

  static PerformanceGroupKind fromName(String? name) => switch (name) {
    'Topic' => topic,
    'Unit' => unit,
    'Lesson' => lesson,
    _ => untagged,
  };
}

/// One group of questions in one student's results.
class PerformanceGroup extends Equatable {
  const PerformanceGroup({
    required this.kind,
    required this.questionCount,
    required this.correctCount,
    required this.percent,
    required this.level,
    this.id,
    this.name,
  });

  factory PerformanceGroup.fromJson(Map<String, dynamic> json) => PerformanceGroup(
    kind: PerformanceGroupKind.fromName(json['kind'] as String?),
    id: json['id'] as String?,
    name: json['name'] as String?,
    questionCount: json['questionCount'] as int,
    correctCount: json['correctCount'] as int,
    percent: _number(json['percent']),
    level: PerformanceLevel.fromName(json['level'] as String?),
  );

  final PerformanceGroupKind kind;
  final String? id;

  /// Null for questions with no topic, unit or lesson.
  final String? name;
  final int questionCount;
  final int correctCount;
  final double percent;
  final PerformanceLevel level;

  @override
  List<Object?> get props => [kind, id, name, questionCount, correctCount, percent, level];
}

/// A student's results in one course, weakest group first.
class CoursePerformance extends Equatable {
  const CoursePerformance({required this.questionCount, required this.level, required this.groups, this.percent});

  factory CoursePerformance.fromJson(Map<String, dynamic> json) => CoursePerformance(
    questionCount: json['questionCount'] as int,
    percent: _numberOrNull(json['percent']),
    level: PerformanceLevel.fromName(json['level'] as String?),
    groups: _list(json['groups'], PerformanceGroup.fromJson),
  );

  final int questionCount;

  /// Null before any results.
  final double? percent;
  final PerformanceLevel level;
  final List<PerformanceGroup> groups;

  bool get isEmpty => questionCount == 0;

  @override
  List<Object?> get props => [questionCount, percent, level, groups];
}

/// A group across the class.
class ClassGroup extends Equatable {
  const ClassGroup({
    required this.kind,
    required this.questionCount,
    required this.percent,
    required this.level,
    required this.studentCount,
    required this.studentsNeedingWork,
    this.id,
    this.name,
  });

  factory ClassGroup.fromJson(Map<String, dynamic> json) => ClassGroup(
    kind: PerformanceGroupKind.fromName(json['kind'] as String?),
    id: json['id'] as String?,
    name: json['name'] as String?,
    questionCount: json['questionCount'] as int,
    percent: _number(json['percent']),
    level: PerformanceLevel.fromName(json['level'] as String?),
    studentCount: json['studentCount'] as int,
    studentsNeedingWork: json['studentsNeedingWork'] as int,
  );

  final PerformanceGroupKind kind;
  final String? id;
  final String? name;
  final int questionCount;
  final double percent;
  final PerformanceLevel level;
  final int studentCount;
  final int studentsNeedingWork;

  @override
  List<Object?> get props => [kind, id, name, questionCount, percent, level, studentCount, studentsNeedingWork];
}

/// One student in the class list.
class StudentPerformanceSummary extends Equatable {
  const StudentPerformanceSummary({
    required this.studentId,
    required this.name,
    required this.questionCount,
    required this.level,
    this.percent,
    this.weakest,
  });

  factory StudentPerformanceSummary.fromJson(Map<String, dynamic> json) => StudentPerformanceSummary(
    studentId: json['studentId'] as String,
    name: json['name'] as String,
    questionCount: json['questionCount'] as int,
    percent: _numberOrNull(json['percent']),
    level: PerformanceLevel.fromName(json['level'] as String?),
    weakest: switch (json['weakest']) {
      final Map<String, dynamic> weakest => PerformanceGroup.fromJson(weakest),
      _ => null,
    },
  );

  final String studentId;
  final String name;
  final int questionCount;
  final double? percent;
  final PerformanceLevel level;
  final PerformanceGroup? weakest;

  bool get hasResults => questionCount > 0;

  @override
  List<Object?> get props => [studentId, name, questionCount, percent, level, weakest];
}

/// The class view of one course (approved students only).
class ClassPerformance extends Equatable {
  const ClassPerformance({
    required this.studentCount,
    required this.studentsWithResults,
    required this.questionCount,
    required this.level,
    required this.groups,
    required this.students,
    this.percent,
  });

  factory ClassPerformance.fromJson(Map<String, dynamic> json) => ClassPerformance(
    studentCount: json['studentCount'] as int,
    studentsWithResults: json['studentsWithResults'] as int,
    questionCount: json['questionCount'] as int,
    percent: _numberOrNull(json['percent']),
    level: PerformanceLevel.fromName(json['level'] as String?),
    groups: _list(json['groups'], ClassGroup.fromJson),
    students: _list(json['students'], StudentPerformanceSummary.fromJson),
  );

  final int studentCount;
  final int studentsWithResults;
  final int questionCount;
  final double? percent;
  final PerformanceLevel level;
  final List<ClassGroup> groups;
  final List<StudentPerformanceSummary> students;

  @override
  List<Object?> get props => [studentCount, studentsWithResults, questionCount, percent, level, groups, students];
}

/// One student's results, as their teacher sees them.
class StudentCoursePerformance extends Equatable {
  const StudentCoursePerformance({required this.studentId, required this.studentName, required this.performance});

  factory StudentCoursePerformance.fromJson(Map<String, dynamic> json) => StudentCoursePerformance(
    studentId: json['studentId'] as String,
    studentName: json['studentName'] as String,
    performance: CoursePerformance.fromJson(json['performance'] as Map<String, dynamic>),
  );

  final String studentId;
  final String studentName;
  final CoursePerformance performance;

  @override
  List<Object?> get props => [studentId, studentName, performance];
}

/// The signed-in student's own results.
abstract interface class PerformanceRepository {
  Future<ApiResult<CoursePerformance>> mine(String courseId);
}

/// Results in the teacher's own courses.
abstract interface class TeacherPerformanceRepository {
  Future<ApiResult<ClassPerformance>> forClass(String courseId);

  Future<ApiResult<StudentCoursePerformance>> forStudent(String courseId, String studentId);
}
