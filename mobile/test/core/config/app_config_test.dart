import 'package:etutor_app/core/config/app_config.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('release builds refuse an API address that is not https', () {
    expect(() => AppConfig.checked('http://10.0.2.2:5258', release: true), throwsStateError);
    expect(() => AppConfig.checked('not a url', release: true), throwsStateError);
    expect(() => AppConfig.checked('https://', release: true), throwsStateError);
  });

  test('release builds accept https, debug builds accept the local http API', () {
    expect(AppConfig.checked('https://api.example.com', release: true).apiBaseUrl, 'https://api.example.com');
    expect(AppConfig.checked('http://10.0.2.2:5258', release: false).apiBaseUrl, 'http://10.0.2.2:5258');
  });
}
