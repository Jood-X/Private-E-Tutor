import '../../../core/api/api_result.dart';
import '../../auth/models/app_user.dart';

class ProfileUpdate {
  const ProfileUpdate({
    required this.displayName,
    required this.preferredLanguage,
    required this.timeZoneId,
    required this.countryCode,
  });

  factory ProfileUpdate.from(AppUser user) => ProfileUpdate(
    displayName: user.displayName,
    preferredLanguage: user.preferredLanguage,
    timeZoneId: user.timeZoneId,
    countryCode: user.countryCode,
  );

  final String displayName;
  final String preferredLanguage;
  final String timeZoneId;
  final String countryCode;
}

class TeachingUpdate {
  const TeachingUpdate({required this.headline, required this.bio, required this.isAcceptingStudents});

  final String headline;
  final String bio;
  final bool isAcceptingStudents;
}

/// The signed-in user's own account: email verification and profile edits (`/api/v1/me/*`).
/// Every update returns the whole profile, which replaces the one held by the session.
abstract interface class AccountRepository {
  /// The current profile (e.g. after a guardian agreed, or the teacher was verified, while the app was away).
  Future<ApiResult<AppUser>> me();

  Future<ApiResult<AppUser>> verifyEmail(String code);

  /// 422 `auth.try_again_later` when a code was sent less than a minute ago.
  Future<ApiResult<void>> sendVerificationCode();

  Future<ApiResult<AppUser>> updateProfile(ProfileUpdate update);

  Future<ApiResult<AppUser>> updateStudy(StudentStudy study);

  Future<ApiResult<AppUser>> updateTeaching(TeachingUpdate update);

  /// Under-18 students: emails a new consent link to [guardianEmail] (decision D38).
  Future<ApiResult<void>> requestGuardianConsent(String guardianEmail);

  /// Everything the app stores about the user, as readable JSON.
  Future<ApiResult<String>> exportData();

  /// Deletes the account after checking [password]; every session ends.
  Future<ApiResult<void>> deleteAccount(String password);
}
