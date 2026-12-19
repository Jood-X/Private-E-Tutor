import 'package:equatable/equatable.dart';

import '../../../core/api/api_result.dart';

/// The fixed study plan and teacher when the platform serves one teacher (decision D43).
class SingleTeacherPlan extends Equatable {
  const SingleTeacherPlan({
    required this.countryCode,
    required this.countryName,
    required this.timeZoneId,
    required this.curriculumId,
    required this.curriculumName,
    required this.subjectId,
    required this.subjectName,
    this.teacherId,
  });

  factory SingleTeacherPlan.fromJson(Map<String, dynamic> json) => SingleTeacherPlan(
    countryCode: json['countryCode'] as String,
    countryName: json['countryName'] as String,
    timeZoneId: json['timeZoneId'] as String,
    curriculumId: json['curriculumId'] as int,
    curriculumName: json['curriculumName'] as String,
    subjectId: json['subjectId'] as int,
    subjectName: json['subjectName'] as String,
    teacherId: json['teacherId'] as String?,
  );

  final String countryCode;
  final String countryName;
  final String timeZoneId;
  final int curriculumId;
  final String curriculumName;
  final int subjectId;
  final String subjectName;

  /// Null until the operator has created the teacher's account.
  final String? teacherId;

  Map<String, Object?> toJson() => {
    'countryCode': countryCode,
    'countryName': countryName,
    'timeZoneId': timeZoneId,
    'curriculumId': curriculumId,
    'curriculumName': curriculumName,
    'subjectId': subjectId,
    'subjectName': subjectName,
    'teacherId': teacherId,
  };

  @override
  List<Object?> get props => [
    countryCode,
    countryName,
    timeZoneId,
    curriculumId,
    curriculumName,
    subjectId,
    subjectName,
    teacherId,
  ];
}

/// What the server says about the platform before anyone signs in (`GET /api/v1/app-config`).
class AppMode extends Equatable {
  const AppMode({required this.teacherSignupOpen, this.singleTeacher});

  factory AppMode.fromJson(Map<String, dynamic> json) => AppMode(
    teacherSignupOpen: json['teacherSignupOpen'] as bool,
    singleTeacher:
        json['singleTeacher'] == null
            ? null
            : SingleTeacherPlan.fromJson(json['singleTeacher'] as Map<String, dynamic>),
  );

  /// The usual platform: many teachers, open teacher sign-up.
  static const multiTeacher = AppMode(teacherSignupOpen: true);

  final bool teacherSignupOpen;
  final SingleTeacherPlan? singleTeacher;

  bool get isSingleTeacher => singleTeacher != null;

  Map<String, Object?> toJson() => {'teacherSignupOpen': teacherSignupOpen, 'singleTeacher': singleTeacher?.toJson()};

  @override
  List<Object?> get props => [teacherSignupOpen, singleTeacher];
}

abstract interface class AppModeRepository {
  Future<ApiResult<AppMode>> load();
}
