import 'dart:convert';

import '../../../core/api/api_client.dart';
import '../../../core/api/api_result.dart';
import '../../auth/data/auth_api_repository.dart';
import '../../auth/models/app_user.dart';
import '../models/account_repository.dart';

class AccountApiRepository implements AccountRepository {
  AccountApiRepository(this._client);

  static const _base = '/api/v1/me';

  final ApiClient _client;

  @override
  Future<ApiResult<AppUser>> me() => _client.get(_base, AuthApiRepository.decodeUser);

  @override
  Future<ApiResult<AppUser>> verifyEmail(String code) =>
      _client.post('$_base/email/verify', {'code': code.trim()}, AuthApiRepository.decodeUser);

  @override
  Future<ApiResult<void>> sendVerificationCode() => _client.postNoContent('$_base/email/verification-code', null);

  @override
  Future<ApiResult<AppUser>> updateProfile(ProfileUpdate update) => _client.put(_base, {
    'displayName': update.displayName.trim(),
    'preferredLanguage': update.preferredLanguage,
    'timeZoneId': update.timeZoneId,
    'countryCode': update.countryCode,
  }, AuthApiRepository.decodeUser);

  @override
  Future<ApiResult<AppUser>> updateStudy(StudentStudy study) => _client.put('$_base/student', {
    'curriculumId': study.curriculumId,
    'gradeLevelId': study.gradeLevelId,
    'streamId': study.streamId,
    'subjectIds': study.subjectIds,
  }, AuthApiRepository.decodeUser);

  @override
  Future<ApiResult<void>> requestGuardianConsent(String guardianEmail) =>
      _client.postNoContent('$_base/guardian-consent', {'guardianEmail': guardianEmail.trim()});

  @override
  Future<ApiResult<String>> exportData() =>
      _client.get('$_base/export', (data) => const JsonEncoder.withIndent('  ').convert(data));

  @override
  Future<ApiResult<void>> deleteAccount(String password) =>
      _client.postNoContent('$_base/delete', {'password': password});

  @override
  Future<ApiResult<AppUser>> updateTeaching(TeachingUpdate update) => _client.put('$_base/teacher', {
    'headline': update.headline.trim(),
    'bio': update.bio.trim(),
    'isAcceptingStudents': update.isAcceptingStudents,
  }, AuthApiRepository.decodeUser);
}
