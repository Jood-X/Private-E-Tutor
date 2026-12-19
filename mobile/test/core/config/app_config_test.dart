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

  test('release builds accept plain http only on this machine (loopback)', () {
    expect(AppConfig.checked('http://localhost:5258', release: true).apiBaseUrl, 'http://localhost:5258');
    expect(AppConfig.checked('http://127.0.0.1:5258', release: true).apiBaseUrl, 'http://127.0.0.1:5258');
    expect(() => AppConfig.checked('http://192.168.1.5:5258', release: true), throwsStateError);
  });
}
