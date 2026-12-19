import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/api/api_result.dart';
import '../data/app_mode_repositories.dart';
import '../models/app_mode.dart';

/// The platform's mode (decision D43), for the whole app. Starts from the last known value and refreshes from the
/// server. Null means not known yet (first start, offline): screens then offer only what every mode allows.
class AppModeCubit extends Cubit<AppMode?> {
  AppModeCubit({required AppModeRepository repository, AppModeCache? cache})
    : _repository = repository,
      _cache = cache,
      super(cache?.read());

  final AppModeRepository _repository;
  final AppModeCache? _cache;

  bool get isSingleTeacher => state?.isSingleTeacher ?? false;

  /// Asks the server again (at start, on return to the app and when the language changes, as names are localized).
  Future<void> refresh() async {
    final result = await _repository.load();
    if (isClosed) return;
    if (result case ApiSuccess(:final value)) {
      emit(value);
      await _cache?.write(value);
    }
  }
}
