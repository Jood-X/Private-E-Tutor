import 'dart:convert';

import 'package:flutter/material.dart';

import 'youtube_embed_native.dart' if (dart.library.js_interop) 'youtube_embed_web.dart' as platform;

/// How the app identifies itself to YouTube's embedded player. YouTube requires embeds to send a Referer naming the
/// app; inside a WebView the documented way is an https URL derived from the application ID (com.etutor.etutor_app).
/// Without it YouTube refuses playback ("This video is unavailable", error 152/153).
const youtubeEmbedReferer = 'https://com.etutor.app/';

/// The official YouTube embed in a WebView: YouTube's own controls (captions, quality, fullscreen), privacy-enhanced
/// mode (youtube-nocookie.com), and fullscreen shown in landscape on a separate route.
/// One reading of the player: where playback is, how long the video is, and whether it is playing.
typedef PlaybackSample = ({double currentTime, double? duration, bool playing});

class YouTubeEmbed extends StatelessWidget {
  const YouTubeEmbed({
    required this.videoId,
    required this.languageCode,
    this.startSeconds = 0,
    this.onSample,
    super.key,
  });

  final String videoId;
  final String languageCode;

  /// Where to resume (the student's last position).
  final int startSeconds;

  /// Called about once a second while the player page is loaded (for progress tracking).
  final ValueChanged<PlaybackSample>? onSample;

  /// The embed page for [videoId]. The student pressed "play", so it starts playing.
  static Uri embedUri(String videoId, String languageCode, {int startSeconds = 0}) =>
      Uri.https('www.youtube-nocookie.com', '/embed/$videoId', {
        'autoplay': '1',
        'playsinline': '1',
        'rel': '0',
        'hl': languageCode,
        'cc_lang_pref': languageCode,
        if (startSeconds > 0) 'start': '$startSeconds',
      });

  /// Reads the page's HTML5 video element (the embed page is the top-level document, so it is readable).
  static const sampleScript =
      "(() => { const v = document.querySelector('video'); "
      "return v ? JSON.stringify([v.currentTime, v.duration, !v.paused && !v.ended]) : ''; })()";

  /// Parses [sampleScript]'s result. Android returns the JSON string itself JSON-encoded, so decode until it is a list.
  static PlaybackSample? parseSample(Object? raw) {
    Object? value = raw;
    for (var i = 0; i < 2 && value is String; i++) {
      if (value.isEmpty) return null;
      try {
        value = jsonDecode(value);
      } on FormatException {
        return null;
      }
    }

    if (value is! List || value.length != 3 || value[0] is! num) return null;
    final duration = value[1];
    return (
      currentTime: (value[0] as num).toDouble(),
      duration: duration is num && duration.isFinite && duration > 0 ? duration.toDouble() : null,
      playing: value[2] == true,
    );
  }

  /// A WebView on the phone, YouTube's iframe on the web (D43).
  @override
  Widget build(BuildContext context) => platform.PlatformYouTubePlayer(embed: this);
}
