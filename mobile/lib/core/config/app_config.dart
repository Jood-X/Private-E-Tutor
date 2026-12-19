import 'package:flutter/foundation.dart';

/// Build-time configuration, supplied with `--dart-define` (see docs/setup.md).
class AppConfig {
  const AppConfig({required this.apiBaseUrl});

  /// Reads values passed at build time. Without `API_BASE_URL` the phone targets the Android emulator (where 10.0.2.2
  /// is the host machine), and the web app talks to the server it was loaded from (same origin, D43).
  factory AppConfig.fromEnvironment() {
    const configured = String.fromEnvironment('API_BASE_URL');
    final apiBaseUrl = configured.isNotEmpty ? configured : (kIsWeb ? Uri.base.origin : 'http://10.0.2.2:5258');
    return AppConfig.checked(apiBaseUrl, release: kReleaseMode);
  }

  /// Release builds must talk to the API over https: tokens and personal data travel on every request. Loopback
  /// addresses are allowed (the traffic never leaves the machine, e.g. trying the web build locally).
  factory AppConfig.checked(String apiBaseUrl, {required bool release}) {
    final uri = Uri.tryParse(apiBaseUrl);
    final loopback = uri != null && uri.scheme == 'http' && (uri.host == 'localhost' || uri.host == '127.0.0.1');
    if (release && !loopback && (uri == null || uri.scheme != 'https' || uri.host.isEmpty)) {
      throw StateError('Release builds need an https API_BASE_URL (docs/setup.md, "Release build").');
    }
    return AppConfig(apiBaseUrl: apiBaseUrl);
  }

  final String apiBaseUrl;
}
