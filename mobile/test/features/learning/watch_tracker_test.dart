import 'package:etutor_app/features/content/models/content_models.dart';
import 'package:etutor_app/features/learning/controllers/watch_tracker.dart';
import 'package:flutter_test/flutter_test.dart';

void play(WatchTracker tracker, double from, double to, {double duration = 600}) {
  for (var t = from; t <= to; t += 1) {
    tracker.sample(currentTime: t, playing: true, duration: duration);
  }
}

void main() {
  test('continuous playback becomes one segment and remembers duration and position', () {
    final tracker = WatchTracker();
    play(tracker, 0, 30);

    expect(tracker.takeSegments(), [const WatchedSegment(0, 30)]);
    expect((tracker.positionSeconds, tracker.durationSeconds), (30, 600));
  });

  test('a seek closes the segment instead of counting the skipped part', () {
    final tracker = WatchTracker();
    play(tracker, 0, 20);
    play(tracker, 300, 310);

    expect(tracker.takeSegments(), [const WatchedSegment(0, 20), const WatchedSegment(300, 310)]);
  });

  test('pausing stops the segment; paused samples never count', () {
    final tracker = WatchTracker();
    play(tracker, 0, 10);
    for (var i = 0; i < 5; i++) {
      tracker.sample(currentTime: 10, playing: false);
    }

    expect(tracker.takeSegments(), [const WatchedSegment(0, 10)]);
    expect(tracker.takeSegments(), isEmpty);
  });

  test('taking segments mid-playback splits cleanly without losing or doubling time', () {
    final tracker = WatchTracker();
    play(tracker, 0, 15);
    final first = tracker.takeSegments();
    play(tracker, 16, 30);

    expect(first, [const WatchedSegment(0, 15)]);
    expect(tracker.takeSegments(), [const WatchedSegment(15, 30)]);
  });

  test('a backward jump (rewatching) is a new segment', () {
    final tracker = WatchTracker();
    play(tracker, 40, 60);
    play(tracker, 10, 20);

    expect(tracker.takeSegments(), [const WatchedSegment(40, 60), const WatchedSegment(10, 20)]);
  });
}
