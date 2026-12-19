import 'package:equatable/equatable.dart';

enum UserRole {
  student,
  teacher,
  unknown;

  static UserRole fromName(String name) => switch (name) {
    'Student' => student,
    'Teacher' => teacher,
    _ => unknown,
  };
}

enum TeacherVerification {
  pending,
  verified,
  rejected;

  static TeacherVerification fromName(String name) => switch (name) {
    'Verified' => verified,
    'Rejected' => rejected,
    _ => pending,
  };
}

class StudentStudy extends Equatable {
  const StudentStudy({required this.curriculumId, required this.gradeLevelId, required this.subjectIds, this.streamId});

  final int curriculumId;
  final int gradeLevelId;
  final int? streamId;
  final List<int> subjectIds;

  @override
  List<Object?> get props => [curriculumId, gradeLevelId, streamId, subjectIds];
}

class TeacherInfo extends Equatable {
  const TeacherInfo({
    required this.headline,
    required this.bio,
    required this.verification,
    required this.isAcceptingStudents,
  });

  final String headline;
  final String bio;
  final TeacherVerification verification;
  final bool isAcceptingStudents;

  @override
  List<Object?> get props => [headline, bio, verification, isAcceptingStudents];
}

/// Whether a parent or guardian has agreed that a student under 18 uses the app (decision D38).
enum GuardianConsent {
  notRequired,
  pending,
  given;

  static GuardianConsent fromName(String? name) => switch (name) {
    'Pending' => pending,
    'Given' => given,
    _ => notRequired,
  };
}

/// The signed-in user's own profile, as returned by the API (`MeDto`).
class AppUser extends Equatable {
  const AppUser({
    required this.id,
    required this.email,
    required this.role,
    required this.displayName,
    required this.preferredLanguage,
    required this.timeZoneId,
    required this.countryCode,
    this.student,
    this.teacher,
    this.emailVerified = true,
    this.guardianConsent = GuardianConsent.notRequired,
    this.guardianEmail,
  });

  final String id;
  final String email;
  final UserRole role;
  final String displayName;
  final String preferredLanguage;
  final String timeZoneId;
  final String countryCode;
  final StudentStudy? student;
  final TeacherInfo? teacher;

  /// False until the user enters the code emailed at sign-up (decision D21).
  final bool emailVerified;

  /// Under-18 students can't join courses or book lessons while this is [GuardianConsent.pending].
  final GuardianConsent guardianConsent;
  final String? guardianEmail;

  AppUser copyWith({String? preferredLanguage}) => AppUser(
    id: id,
    email: email,
    role: role,
    displayName: displayName,
    preferredLanguage: preferredLanguage ?? this.preferredLanguage,
    timeZoneId: timeZoneId,
    countryCode: countryCode,
    student: student,
    teacher: teacher,
    emailVerified: emailVerified,
    guardianConsent: guardianConsent,
    guardianEmail: guardianEmail,
  );

  @override
  List<Object?> get props => [
    id,
    email,
    role,
    displayName,
    preferredLanguage,
    timeZoneId,
    countryCode,
    student,
    teacher,
    emailVerified,
    guardianConsent,
    guardianEmail,
  ];
}
