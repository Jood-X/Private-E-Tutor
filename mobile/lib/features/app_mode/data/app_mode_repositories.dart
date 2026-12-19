import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/api/api_client.dart';
import '../../../core/api/api_result.dart';
import '../models/app_mode.dart';

/// [AppModeRepository] backed by `GET /api/v1/app-config` (public; names follow the app's language).
class AppModeApiRepository implements AppModeRepository {
  AppModeApiRepository(this._client);

  final ApiClient _client;

  @override
  Future<ApiResult<AppMode>> load() =>
      _client.get('/api/v1/app-config', (data) => AppMode.fromJson(data as Map<String, dynamic>));
}

/// The last app mode the server gave, so the app starts right away (and offline) with the right screens.
class AppModeCache {
  AppModeCache(this._preferences);

  static const _key = 'app.mode';

  final SharedPreferences _preferences;

  AppMode? read() {
    final raw = _preferences.getString(_key);
    if (raw == null) return null;
    try {
      return AppMode.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } on FormatException {
      return null;
    } on TypeError {
      return null;
    }
  }

  Future<void> write(AppMode mode) => _preferences.setString(_key, jsonEncode(mode.toJson()));
}
