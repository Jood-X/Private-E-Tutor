import 'package:shared_preferences/shared_preferences.dart';

/// When a student last looked at their lesson requests, per user, kept on the device. Decisions made after that
/// show as a badge on the Schedule tab.
abstract interface class SeenDecisionsStore {
  DateTime? read(String userId);

  Future<void> write(String userId, DateTime seenAt);
}

class PreferencesSeenDecisionsStore implements SeenDecisionsStore {
  PreferencesSeenDecisionsStore(this._preferences);

  final SharedPreferences _preferences;

  static String _key(String userId) => 'schedule.decisionsSeenAt.$userId';

  @override
  DateTime? read(String userId) {
    final value = _preferences.getString(_key(userId));
    return value == null ? null : DateTime.tryParse(value);
  }

  @override
  Future<void> write(String userId, DateTime seenAt) =>
      _preferences.setString(_key(userId), seenAt.toUtc().toIso8601String());
}

/// For tests and for a session without storage.
class MemorySeenDecisionsStore implements SeenDecisionsStore {
  final Map<String, DateTime> _seen = {};

  @override
  DateTime? read(String userId) => _seen[userId];

  @override
  Future<void> write(String userId, DateTime seenAt) async => _seen[userId] = seenAt;
}
