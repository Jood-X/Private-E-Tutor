import '../../content/models/content_models.dart';

/// Turns once-a-second playhead samples into the segments the student actually watched.
///
/// A sample extends the open segment when playback moved forward by a plausible amount since the last sample;
/// a seek, a pause or a gap closes it. Only watched stretches are reported, so scrubbing through a video never
/// counts as watching it (the server also counts each 5-second bucket once).
class WatchTracker {
  /// Largest forward step between two samples that still counts as continuous playback (sampling jitter, 2x speed).
  static const maxStepSeconds = 2.5;

  final List<WatchedSegment> _closed = [];
  double? _segmentStart;
  double? _last;
  double _position = 0;
  double? _duration;

  /// Where playback is now (for resuming later).
  int get positionSeconds => _position.floor();

  /// The video's duration as the player reports it; null until known.
  int? get durationSeconds => _duration?.round();

  void sample({required double currentTime, required bool playing, double? duration}) {
    if (duration != null && duration.isFinite && duration > 0) _duration = duration;
    _position = currentTime;
    final last = _last;
    _last = currentTime;
    final step = last == null ? null : currentTime - last;
    final continuous = playing && step != null && step >= 0 && step <= maxStepSeconds;
    if (continuous) {
      _segmentStart ??= last;
      return;
    }

    _close(last);
    // A sample during playback after a jump starts a new potential segment at the new position.
    if (playing) _segmentStart = currentTime;
  }

  /// Segments watched since the last call (the open one is closed at the current position and reopened there).
  List<WatchedSegment> takeSegments() {
    final open = _segmentStart;
    if (open != null && _last != null) {
      _close(_last);
      _segmentStart = _last;
    }

    final taken = List<WatchedSegment>.of(_closed);
    _closed.clear();
    return taken;
  }

  void _close(double? end) {
    final start = _segmentStart;
    _segmentStart = null;
    if (start == null || end == null) return;
    final from = start.floor();
    final to = end.floor();
    if (to > from) _closed.add(WatchedSegment(from, to));
  }
}
