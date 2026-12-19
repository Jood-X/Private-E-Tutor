import 'package:flutter/foundation.dart';

/// Build-time configuration, supplied with `--dart-define` (see docs/setup.md).
class AppConfig {
  const AppConfig({required this.apiBaseUrl});

  /// Reads values passed at build time. The default targets the Android emulator,
  /// where 10.0.2.2 is the host machine's localhost.
  factory AppConfig.fromEnvironment() => AppConfig.checked(
    const String.fromEnvironment('API_BASE_URL', defaultValue: 'http://10.0.2.2:5258'),
    release: kReleaseMode,
  );

  /// Release builds must talk to the API over https: tokens and personal data travel on every request.
  factory AppConfig.checked(String apiBaseUrl, {required bool release}) {
    final uri = Uri.tryParse(apiBaseUrl);
    if (release && (uri == null || uri.scheme != 'https' || uri.host.isEmpty)) {
      throw StateError('Release builds need an https API_BASE_URL (docs/setup.md, "Release build").');
    }
    return AppConfig(apiBaseUrl: apiBaseUrl);
  }

  final String apiBaseUrl;
}
