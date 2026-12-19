import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

import 'youtube_embed.dart';

/// Hosts the embedded player may navigate within. Anything else (e.g. "Watch on YouTube") opens outside the app.
const _embedHosts = {'www.youtube-nocookie.com', 'www.youtube.com', 'youtube.com'};

/// Phone: the embed page in a WebView, sampled through its HTML5 video element (D28).
/// [embed] holds what to play.
class PlatformYouTubePlayer extends StatefulWidget {
  const PlatformYouTubePlayer({required this.embed, super.key});

  final YouTubeEmbed embed;

  @override
  State<PlatformYouTubePlayer> createState() => _YouTubeEmbedState();
}

class _YouTubeEmbedState extends State<PlatformYouTubePlayer> {
  late final WebViewController _controller;
  bool _loading = true;
  Timer? _sampler;

  @override
  void initState() {
    super.initState();
    _controller =
        WebViewController()
          ..setJavaScriptMode(JavaScriptMode.unrestricted)
          ..setBackgroundColor(Colors.black)
          ..setNavigationDelegate(
            NavigationDelegate(
              onPageFinished: (_) {
                if (!mounted) return;
                setState(() => _loading = false);
                if (widget.embed.onSample != null) {
                  _sampler ??= Timer.periodic(const Duration(seconds: 1), (_) => _readPlayback());
                }
              },
              onNavigationRequest: (request) {
                final uri = Uri.tryParse(request.url);
                if (uri != null &&
                    uri.scheme == 'https' &&
                    _embedHosts.contains(uri.host) &&
                    uri.path.startsWith('/embed/')) {
                  return NavigationDecision.navigate;
                }
                // Links out of the player (title, logo, "Watch on YouTube") open in the YouTube app or browser.
                if (uri != null && uri.scheme == 'https') launchUrl(uri, mode: LaunchMode.externalApplication);
                return NavigationDecision.prevent;
              },
            ),
          )
          ..loadRequest(
            YouTubeEmbed.embedUri(
              widget.embed.videoId,
              widget.embed.languageCode,
              startSeconds: widget.embed.startSeconds,
            ),
            headers: const {'Referer': youtubeEmbedReferer},
          );

    if (_controller.platform case final AndroidWebViewController android) {
      android
        ..setMediaPlaybackRequiresUserGesture(false)
        ..setCustomWidgetCallbacks(onShowCustomWidget: _enterFullscreen, onHideCustomWidget: _exitFullscreen);
    }
  }

  bool _fullscreen = false;

  Future<void> _readPlayback() async {
    try {
      final sample = YouTubeEmbed.parseSample(
        await _controller.runJavaScriptReturningResult(YouTubeEmbed.sampleScript),
      );
      if (sample != null && mounted) widget.embed.onSample?.call(sample);
    } on Object {
      // The page may be navigating or not ready yet; the next tick tries again.
    }
  }

  void _enterFullscreen(Widget video, void Function() onHidden) {
    _fullscreen = true;
    SystemChrome.setPreferredOrientations([DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    Navigator.of(context, rootNavigator: true)
        .push(
          MaterialPageRoute<void>(
            fullscreenDialog: true,
            builder:
                (_) => PopScope(
                  // Back leaves fullscreen through the player, so it stays in sync.
                  canPop: false,
                  onPopInvokedWithResult: (didPop, _) {
                    if (!didPop) onHidden();
                  },
                  child: ColoredBox(color: Colors.black, child: Center(child: video)),
                ),
          ),
        )
        .whenComplete(_restoreOrientation);
  }

  void _exitFullscreen() {
    if (!_fullscreen) return;
    _fullscreen = false;
    Navigator.of(context, rootNavigator: true).pop();
  }

  void _restoreOrientation() {
    SystemChrome.setPreferredOrientations(DeviceOrientation.values);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  }

  @override
  void dispose() {
    _sampler?.cancel();
    if (_fullscreen) _restoreOrientation();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AspectRatio(
    aspectRatio: 16 / 9,
    child: ColoredBox(
      color: Colors.black,
      child: Stack(
        fit: StackFit.expand,
        children: [
          WebViewWidget(controller: _controller),
          if (_loading) const Center(child: CircularProgressIndicator(color: Colors.white)),
        ],
      ),
    ),
  );
}
