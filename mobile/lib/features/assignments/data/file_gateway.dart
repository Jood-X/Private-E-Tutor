import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';

import '../models/assignment_models.dart';

/// Picking a file on the device and opening a downloaded one. An interface so widget tests can fake it.
abstract interface class FileGateway {
  /// A file with one of [extensions] (default: PDF, PNG or JPEG) chosen by the user, or null when they cancel.
  Future<PickedFile?> pick({List<String> extensions = AssignmentLimits.allowedExtensions});

  /// Saves the bytes to the app's temporary folder and opens them with the device's viewer. False if none could.
  Future<bool> open(String fileName, Uint8List bytes);

  /// Lets the user choose where to save the file (system "save as" dialog). False when they cancel.
  Future<bool> save(String fileName, Uint8List bytes);
}

class DeviceFileGateway implements FileGateway {
  const DeviceFileGateway();

  @override
  Future<PickedFile?> pick({List<String> extensions = AssignmentLimits.allowedExtensions}) async {
    final result = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: extensions, withData: true);
    final file = result?.files.singleOrNull;
    final bytes = file?.bytes;
    if (file == null || bytes == null) return null;
    return PickedFile(name: file.name, bytes: bytes);
  }

  @override
  Future<bool> open(String fileName, Uint8List bytes) async {
    // A fresh folder per file keeps the original name without clashing; the OS clears the temp folder.
    final folder = await (await getTemporaryDirectory()).createTemp('etutor_');
    final safeName = fileName.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    final file = File('${folder.path}${Platform.pathSeparator}$safeName');
    await file.writeAsBytes(bytes, flush: true);
    final result = await OpenFilex.open(file.path);
    return result.type == ResultType.done;
  }

  @override
  Future<bool> save(String fileName, Uint8List bytes) async =>
      await FilePicker.saveFile(fileName: fileName, bytes: bytes) != null;
}
