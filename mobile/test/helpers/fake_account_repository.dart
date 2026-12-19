import 'package:etutor_app/core/api/api_result.dart';
import 'package:etutor_app/features/account/models/account_repository.dart';
import 'package:etutor_app/features/auth/models/app_user.dart';

/// In-memory [AccountRepository]: answers with [user] updated by each request; records what it received.
class FakeAccountRepository implements AccountRepository {
  FakeAccountRepository({this.user});

  AppUser? user;
  ApiResult<AppUser>? verifyResult;
  ApiResult<void> resendResult = const ApiSuccess(null);
  final List<String> codes = [];
  final List<ProfileUpdate> profileUpdates = [];
  final List<StudentStudy> studyUpdates = [];
  final List<TeachingUpdate> teachingUpdates = [];
  int resendCalls = 0;

  AppUser _rebuild({
    String? displayName,
    String? preferredLanguage,
    String? timeZoneId,
    String? countryCode,
    StudentStudy? student,
    TeacherInfo? teacher,
    bool? emailVerified,
  }) {
    final current = user!;
    return user = AppUser(
      id: current.id,
      email: current.email,
      role: current.role,
      displayName: displayName ?? current.displayName,
      preferredLanguage: preferredLanguage ?? current.preferredLanguage,
      timeZoneId: timeZoneId ?? current.timeZoneId,
      countryCode: countryCode ?? current.countryCode,
      student: student ?? current.student,
      teacher: teacher ?? current.teacher,
      emailVerified: emailVerified ?? current.emailVerified,
    );
  }

  @override
  Future<ApiResult<AppUser>> me() async => ApiSuccess(user!);

  @override
  Future<ApiResult<AppUser>> verifyEmail(String code) async {
    codes.add(code);
    return verifyResult ?? ApiSuccess(_rebuild(emailVerified: true));
  }

  @override
  Future<ApiResult<void>> sendVerificationCode() async {
    resendCalls++;
    return resendResult;
  }

  @override
  Future<ApiResult<AppUser>> updateProfile(ProfileUpdate update) async {
    profileUpdates.add(update);
    return ApiSuccess(
      _rebuild(
        displayName: update.displayName.trim(),
        preferredLanguage: update.preferredLanguage,
        timeZoneId: update.timeZoneId,
        countryCode: update.countryCode,
      ),
    );
  }

  @override
  Future<ApiResult<AppUser>> updateStudy(StudentStudy study) async {
    studyUpdates.add(study);
    return ApiSuccess(_rebuild(student: study));
  }

  @override
  Future<ApiResult<AppUser>> updateTeaching(TeachingUpdate update) async {
    teachingUpdates.add(update);
    final teacher = user!.teacher!;
    return ApiSuccess(
      _rebuild(
        teacher: TeacherInfo(
          headline: update.headline,
          bio: update.bio,
          verification: teacher.verification,
          isAcceptingStudents: update.isAcceptingStudents,
        ),
      ),
    );
  }

  final List<String> consentEmails = [];
  final List<String> deletePasswords = [];
  ApiResult<void> deleteResult = const ApiSuccess(null);
  String exportJson = '{"profile": {"email": "lina@etutor.test"}}';

  @override
  Future<ApiResult<void>> requestGuardianConsent(String guardianEmail) async {
    consentEmails.add(guardianEmail);
    return const ApiSuccess(null);
  }

  @override
  Future<ApiResult<String>> exportData() async => ApiSuccess(exportJson);

  @override
  Future<ApiResult<void>> deleteAccount(String password) async {
    deletePasswords.add(password);
    return deleteResult;
  }
}
