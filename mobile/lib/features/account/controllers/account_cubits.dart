import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/api/api_failure.dart';
import '../../../core/api/api_result.dart';
import '../../auth/controllers/form_submission.dart';
import '../../auth/controllers/session_cubit.dart';
import '../../auth/models/app_user.dart';
import '../../auth/models/auth_repository.dart';
import '../../auth/models/credential_rules.dart';
import '../../onboarding/models/catalog_models.dart';
import '../../onboarding/models/catalog_repository.dart';
import '../models/account_repository.dart';

/// Wait between two emailed codes; mirrors the server's cooldown.
const resendCooldown = Duration(seconds: 60);

// ---------------------------------------------------------------------------
// Forgot password

enum ForgotStep { email, code, done }

class ForgotPasswordState extends Equatable {
  const ForgotPasswordState({
    this.step = ForgotStep.email,
    this.email = '',
    this.form = const FormSubmission(),
    this.resendAt,
  });

  final ForgotStep step;
  final String email;
  final FormSubmission form;

  /// When "Send a new code" becomes available again.
  final DateTime? resendAt;

  ForgotPasswordState copyWith({ForgotStep? step, String? email, FormSubmission? form, DateTime? resendAt}) =>
      ForgotPasswordState(
        step: step ?? this.step,
        email: email ?? this.email,
        form: form ?? this.form,
        resendAt: resendAt ?? this.resendAt,
      );

  @override
  List<Object?> get props => [step, email, form, resendAt];
}

/// "Forgot password": email → code and new password → done. The server never says whether the email
/// has an account, so the code step always follows a valid email.
class ForgotPasswordCubit extends Cubit<ForgotPasswordState> {
  ForgotPasswordCubit({required AuthRepository repository, DateTime Function()? now, String initialEmail = ''})
    : _repository = repository,
      _now = now ?? DateTime.now,
      super(ForgotPasswordState(email: initialEmail));

  final AuthRepository _repository;
  final DateTime Function() _now;

  Future<void> requestCode(String email) async {
    if (state.form.isSubmitting) return;
    final problems = collectProblems({'email': CredentialRules.email(email)});
    if (problems.isNotEmpty) {
      emit(state.copyWith(form: state.form.invalid(problems)));
      return;
    }

    emit(state.copyWith(form: FormSubmission.submitting));
    final result = await _repository.forgotPassword(email);
    if (isClosed) return;
    switch (result) {
      case ApiSuccess():
        emit(ForgotPasswordState(step: ForgotStep.code, email: email.trim(), resendAt: _now().add(resendCooldown)));
      case ApiError(:final failure):
        emit(state.copyWith(form: FormSubmission.failed(failure)));
    }
  }

  /// Asks again for the same email. Returns false if the server could not be reached.
  Future<bool> resend() async {
    final result = await _repository.forgotPassword(state.email);
    if (isClosed) return false;
    if (result is ApiError<void>) {
      emit(state.copyWith(form: FormSubmission.failed(result.failure)));
      return false;
    }
    emit(state.copyWith(resendAt: _now().add(resendCooldown), form: const FormSubmission()));
    return true;
  }

  void changeEmail() => emit(ForgotPasswordState(email: state.email));

  Future<void> reset({required String code, required String newPassword}) async {
    if (state.form.isSubmitting) return;
    final problems = collectProblems({
      'code': CredentialRules.code(code),
      'newPassword': CredentialRules.newPassword(newPassword),
    });
    if (problems.isNotEmpty) {
      emit(state.copyWith(form: state.form.invalid(problems)));
      return;
    }

    emit(state.copyWith(form: FormSubmission.submitting));
    final result = await _repository.resetPassword(email: state.email, code: code, newPassword: newPassword);
    if (isClosed) return;
    switch (result) {
      case ApiSuccess():
        emit(state.copyWith(step: ForgotStep.done, form: const FormSubmission()));
      case ApiError(:final failure):
        emit(state.copyWith(form: FormSubmission.failed(failure)));
    }
  }
}

// ---------------------------------------------------------------------------
// Email verification

class VerifyEmailState extends Equatable {
  const VerifyEmailState({this.form = const FormSubmission(), this.resendAt, this.verified = false, this.resent = 0});

  final FormSubmission form;
  final DateTime? resendAt;
  final bool verified;

  /// Counts successful resends, so the view can confirm each one.
  final int resent;

  VerifyEmailState copyWith({FormSubmission? form, DateTime? resendAt, bool? verified, int? resent}) =>
      VerifyEmailState(
        form: form ?? this.form,
        resendAt: resendAt ?? this.resendAt,
        verified: verified ?? this.verified,
        resent: resent ?? this.resent,
      );

  @override
  List<Object?> get props => [form, resendAt, verified, resent];
}

class VerifyEmailCubit extends Cubit<VerifyEmailState> {
  VerifyEmailCubit({required AccountRepository repository, required SessionCubit session, DateTime Function()? now})
    : _repository = repository,
      _session = session,
      _now = now ?? DateTime.now,
      super(const VerifyEmailState());

  final AccountRepository _repository;
  final SessionCubit _session;
  final DateTime Function() _now;

  Future<void> verify(String code) async {
    if (state.form.isSubmitting) return;
    final problems = collectProblems({'code': CredentialRules.code(code)});
    if (problems.isNotEmpty) {
      emit(state.copyWith(form: state.form.invalid(problems)));
      return;
    }

    emit(state.copyWith(form: FormSubmission.submitting));
    final result = await _repository.verifyEmail(code);
    if (isClosed) return;
    switch (result) {
      case ApiSuccess(:final value):
        _session.updateUser(value);
        emit(state.copyWith(form: const FormSubmission(), verified: true));
      case ApiError(:final failure):
        emit(state.copyWith(form: FormSubmission.failed(failure)));
    }
  }

  /// Returns true when a new code was sent.
  Future<bool> resend() async {
    final result = await _repository.sendVerificationCode();
    if (isClosed) return false;
    switch (result) {
      case ApiSuccess():
        emit(
          state.copyWith(form: const FormSubmission(), resendAt: _now().add(resendCooldown), resent: state.resent + 1),
        );
        return true;
      case ApiError(:final failure):
        // Within the cooldown the server refuses; restart the countdown rather than showing an error.
        final cooling = failure.errors.any((error) => error.code == 'auth.try_again_later');
        emit(
          state.copyWith(
            form: cooling ? const FormSubmission() : FormSubmission.failed(failure),
            resendAt: cooling ? _now().add(resendCooldown) : null,
          ),
        );
        return false;
    }
  }
}

// ---------------------------------------------------------------------------
// Profile edits

class SaveState extends Equatable {
  const SaveState({this.form = const FormSubmission(), this.saved = false});

  final FormSubmission form;
  final bool saved;

  @override
  List<Object?> get props => [form, saved];
}

/// Saves one profile form and hands the returned profile to the session.
class ProfileSaveCubit extends Cubit<SaveState> {
  ProfileSaveCubit({required AccountRepository repository, required SessionCubit session})
    : _repository = repository,
      _session = session,
      super(const SaveState());

  final AccountRepository _repository;
  final SessionCubit _session;

  AccountRepository get repository => _repository;

  void invalid(Map<String, InputProblem> problems) => emit(SaveState(form: state.form.invalid(problems)));

  Future<void> save(Future<ApiResult<AppUser>> Function(AccountRepository repository) request) async {
    if (state.form.isSubmitting) return;
    emit(const SaveState(form: FormSubmission.submitting));
    final result = await request(_repository);
    if (isClosed) return;
    switch (result) {
      case ApiSuccess(:final value):
        _session.updateUser(value);
        emit(const SaveState(saved: true));
      case ApiError(:final failure):
        emit(SaveState(form: FormSubmission.failed(failure)));
    }
  }
}

/// Countries for the profile form.
class CountryOptionsCubit extends Cubit<CountryOptionsState> {
  CountryOptionsCubit(this._catalog) : super(const CountryOptionsState());

  final CatalogRepository _catalog;

  Future<void> load() async {
    emit(const CountryOptionsState(loading: true));
    final result = await _catalog.getCountries();
    if (isClosed) return;
    switch (result) {
      case ApiSuccess(:final value):
        emit(CountryOptionsState(countries: value));
      case ApiError(:final failure):
        emit(CountryOptionsState(failure: failure));
    }
  }
}

class CountryOptionsState extends Equatable {
  const CountryOptionsState({this.loading = false, this.countries = const [], this.failure});

  final bool loading;
  final List<Country> countries;
  final ApiFailure? failure;

  @override
  List<Object?> get props => [loading, countries, failure];
}

/// Finds the student's curriculum so their grade, stream and subjects can be edited within it.
class StudyCurriculumCubit extends Cubit<StudyCurriculumState> {
  StudyCurriculumCubit({required CatalogRepository catalog, required String countryCode, required int curriculumId})
    : _catalog = catalog,
      _countryCode = countryCode,
      _curriculumId = curriculumId,
      super(const StudyCurriculumState());

  final CatalogRepository _catalog;
  final String _countryCode;
  final int _curriculumId;

  Future<void> load() async {
    emit(const StudyCurriculumState(loading: true));
    final result = await _catalog.getCurricula(_countryCode);
    if (isClosed) return;
    switch (result) {
      case ApiSuccess(:final value):
        final match = value.where((curriculum) => curriculum.id == _curriculumId);
        emit(StudyCurriculumState(curriculum: match.isEmpty ? null : match.first, missing: match.isEmpty));
      case ApiError(:final failure):
        emit(StudyCurriculumState(failure: failure));
    }
  }
}

class StudyCurriculumState extends Equatable {
  const StudyCurriculumState({this.loading = false, this.curriculum, this.missing = false, this.failure});

  final bool loading;
  final Curriculum? curriculum;

  /// The curriculum is no longer offered in the user's country.
  final bool missing;
  final ApiFailure? failure;

  @override
  List<Object?> get props => [loading, curriculum, missing, failure];
}

// ---------------------------------------------------------------------------
// Your data and account (decision D38)

class AccountDataState extends Equatable {
  const AccountDataState({this.busy = false, this.consentSent = 0});

  final bool busy;

  /// Counts guardian emails sent from this screen, so the view can confirm each one.
  final int consentSent;

  @override
  List<Object?> get props => [busy, consentSent];
}

/// Download my data, delete my account, and (under 18) the guardian's consent email.
class AccountDataCubit extends Cubit<AccountDataState> {
  AccountDataCubit({required AccountRepository repository, required SessionCubit session})
    : _repository = repository,
      _session = session,
      super(const AccountDataState());

  final AccountRepository _repository;
  final SessionCubit _session;

  Future<ApiResult<String>> export() => _busy(_repository.exportData);

  /// On success the account is gone and the user is signed out on this device.
  Future<ApiFailure?> delete(String password) async {
    final result = await _busy(() => _repository.deleteAccount(password));
    if (result case ApiError(:final failure)) return failure;
    await _session.signOutLocally();
    return null;
  }

  Future<ApiFailure?> requestConsent(String guardianEmail) async {
    final result = await _busy(() => _repository.requestGuardianConsent(guardianEmail));
    if (result case ApiError(:final failure)) return failure;
    if (!isClosed) emit(AccountDataState(consentSent: state.consentSent + 1));
    return null;
  }

  Future<ApiResult<T>> _busy<T>(Future<ApiResult<T>> Function() request) async {
    emit(AccountDataState(busy: true, consentSent: state.consentSent));
    final result = await request();
    if (!isClosed) emit(AccountDataState(consentSent: state.consentSent));
    return result;
  }
}
