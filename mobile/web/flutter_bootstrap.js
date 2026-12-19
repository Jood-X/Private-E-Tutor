{{flutter_js}}
{{flutter_build_config}}

// No service worker: the server revalidates every file (Cache-Control: no-cache), so offline caching would only
// risk serving an old version after a release (D43).
_flutter.loader.load();
