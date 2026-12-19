import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';

/// Phone: writes the bytes to the app's temporary folder and opens them with the device's viewer.
Future<bool> openFile(String fileName, Uint8List bytes) async {
  // A fresh folder per file keeps the original name without clashing; the OS clears the temp folder.
  final folder = await (await getTemporaryDirectory()).createTemp('etutor_');
  final safeName = fileName.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
  final file = File('${folder.path}${Platform.pathSeparator}$safeName');
  await file.writeAsBytes(bytes, flush: true);
  final result = await OpenFilex.open(file.path);
  return result.type == ResultType.done;
}

/// Phone: the system "save as" dialog.
Future<bool> saveFile(String fileName, Uint8List bytes) async =>
    await FilePicker.saveFile(fileName: fileName, bytes: bytes) != null;
