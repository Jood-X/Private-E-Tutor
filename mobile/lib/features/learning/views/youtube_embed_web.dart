import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:ui_web' as ui_web;

import 'package:flutter/material.dart';
import 'package:web/web.dart' as web;

import 'youtube_embed.dart';

/// Web: YouTube's iframe player in the page (D43). The player's own messages (its IFrame API, turned on with
/// `enablejsapi=1`) report where playback is, so watch progress is tracked the same way as on the phone.
/// [embed] holds what to play.
class PlatformYouTubePlayer extends StatefulWidget {
  const PlatformYouTubePlayer({required this.embed, super.key});

  final YouTubeEmbed embed;

  @override
  State<PlatformYouTubePlayer> createState() => _WebYouTubeEmbedState();
}

/// Origins the player's messages may come from.
bool _fromYouTube(String origin) {
  final host = Uri.tryParse(origin)?.host ?? '';
  return host == 'www.youtube-nocookie.com' || host == 'www.youtube.com' || host == 'youtube.com';
}

class _WebYouTubeEmbedState extends State<PlatformYouTubePlayer> {
  static int _nextView = 0;

  late final String _viewType = 'etutor-youtube-${_nextView++}';
  late final JSFunction _onMessage = _handleMessage.toJS;
  web.HTMLIFrameElement? _frame;
  Timer? _sampler;
  final List<Timer> _handshakes = [];

  double? _currentTime;
  double? _duration;
  bool _playing = false;

  @override
  void initState() {
    super.initState();
    final base = YouTubeEmbed.embedUri(
      widget.embed.videoId,
      widget.embed.languageCode,
      startSeconds: widget.embed.startSeconds,
    );
    final src = base.replace(
      queryParameters: {...base.queryParameters, 'enablejsapi': '1', 'origin': web.window.location.origin},
    );
    ui_web.platformViewRegistry.registerViewFactory(_viewType, (int _) {
      final frame =
          web.document.createElement('iframe') as web.HTMLIFrameElement
            ..src = src.toString()
            ..allow = 'autoplay; encrypted-media; fullscreen; picture-in-picture'
            ..allowFullscreen = true
            ..title = 'YouTube';
      frame.style
        ..border = 'none'
        ..width = '100%'
        ..height = '100%';
      frame.addEventListener('load', ((web.Event _) => _startListening()).toJS);
      _frame = frame;
      return frame;
    });
    web.window.addEventListener('message', _onMessage);
    if (widget.embed.onSample != null) {
      _sampler = Timer.periodic(const Duration(seconds: 1), (_) => _emit());
    }
  }

  /// Asks the player to report its state. Sent a few times because the player may still be starting up.
  void _startListening() {
    for (final delay in const [Duration.zero, Duration(seconds: 1), Duration(seconds: 3)]) {
      _handshakes.add(
        Timer(delay, () {
          final message = jsonEncode({'event': 'listening', 'id': _viewType, 'channel': 'widget'});
          _frame?.contentWindow?.postMessage(message.toJS, '*'.toJS);
        }),
      );
    }
  }

  void _handleMessage(web.MessageEvent event) {
    if (!_fromYouTube(event.origin)) return;
    final data = event.data.dartify();
    if (data is! String) return;
    final Object? decoded;
    try {
      decoded = jsonDecode(data);
    } on FormatException {
      return;
    }

    if (decoded is! Map) return;
    final info = decoded['info'];
    switch (decoded['event']) {
      case 'infoDelivery' || 'initialDelivery' when info is Map:
        if (info['currentTime'] case final num time) _currentTime = time.toDouble();
        if (info['duration'] case final num duration when duration > 0) _duration = duration.toDouble();
        if (info['playerState'] case final num state) _playing = state == 1;
      case 'onStateChange' when info is num:
        _playing = info == 1;
    }
  }

  void _emit() {
    final time = _currentTime;
    if (time == null || !mounted) return;
    widget.embed.onSample?.call((currentTime: time, duration: _duration, playing: _playing));
  }

  @override
  void dispose() {
    _sampler?.cancel();
    for (final timer in _handshakes) {
      timer.cancel();
    }
    web.window.removeEventListener('message', _onMessage);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AspectRatio(
    aspectRatio: 16 / 9,
    child: ColoredBox(color: Colors.black, child: HtmlElementView(viewType: _viewType)),
  );
}
