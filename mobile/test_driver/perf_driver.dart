import 'package:flutter_driver/flutter_driver.dart' as driver;
import 'package:integration_test/integration_test_driver.dart';

/// Writes a timeline summary per traced action (see integration_test/scrolling_benchmark_test.dart).
Future<void> main() => integrationDriver(
  responseDataCallback: (data) async {
    if (data == null) return;
    for (final entry in data.entries) {
      final timeline = driver.Timeline.fromJson(entry.value as Map<String, dynamic>);
      await driver.TimelineSummary.summarize(timeline).writeTimelineToFile(entry.key, pretty: true);
    }
  },
);
