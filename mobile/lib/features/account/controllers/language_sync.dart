import 'dart:async';

import '../../../core/api/api_result.dart';
import '../../auth/controllers/session_cubit.dart';
import '../../settings/controllers/language_cubit.dart';
import '../models/account_repository.dart';

/// Saves the app language to the signed-in user's profile whenever it changes in Settings, so emails and
/// server messages use it too. Best effort: offline changes are kept on the device and retried on the next
/// change.
class LanguageSync {
  LanguageSync({required LanguageCubit languages, required SessionCubit session, required AccountRepository account})
    : _languages = languages,
      _session = session,
      _account = account;

  final LanguageCubit _languages;
  final SessionCubit _session;
  final AccountRepository _account;
  StreamSubscription<Object?>? _subscription;

  void start() => _subscription ??= _languages.stream.listen((_) => sync());

  Future<void> stop() async => _subscription?.cancel();

  Future<void> sync() async {
    final user = _session.state.user;
    final code = _languages.state.code;
    if (user == null || user.preferredLanguage == code) return;
    final result = await _account.updateProfile(ProfileUpdate.from(user.copyWith(preferredLanguage: code)));
    if (result case ApiSuccess(:final value)) _session.updateUser(value);
  }
}
