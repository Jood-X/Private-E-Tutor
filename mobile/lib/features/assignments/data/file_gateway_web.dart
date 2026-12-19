import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

/// Browser: shows the file in a new tab (PDFs and images open in the browser's own viewer).
Future<bool> openFile(String fileName, Uint8List bytes) async {
  final url = _objectUrl(fileName, bytes);
  final tab = web.window.open(url, '_blank');
  _revokeLater(url);
  return tab != null;
}

/// Browser: a normal download with the original file name.
Future<bool> saveFile(String fileName, Uint8List bytes) async {
  final url = _objectUrl(fileName, bytes);
  final link =
      web.document.createElement('a') as web.HTMLAnchorElement
        ..href = url
        ..download = fileName;
  web.document.body?.append(link);
  link.click();
  link.remove();
  _revokeLater(url);
  return true;
}

String _objectUrl(String fileName, Uint8List bytes) {
  final lower = fileName.toLowerCase();
  final type =
      lower.endsWith('.pdf')
          ? 'application/pdf'
          : lower.endsWith('.png')
          ? 'image/png'
          : lower.endsWith('.jpg') || lower.endsWith('.jpeg')
          ? 'image/jpeg'
          : lower.endsWith('.json')
          ? 'application/json'
          : 'application/octet-stream';
  final blob = web.Blob([bytes.toJS].toJS, web.BlobPropertyBag(type: type));
  return web.URL.createObjectURL(blob);
}

/// The new tab or download needs the URL for a moment; free the memory afterwards.
void _revokeLater(String url) => Timer(const Duration(minutes: 1), () => web.URL.revokeObjectURL(url));
