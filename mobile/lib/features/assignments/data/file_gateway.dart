import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';

import '../models/assignment_models.dart';
import 'file_gateway_io.dart' if (dart.library.js_interop) 'file_gateway_web.dart' as platform;

/// Picking a file on the device and opening a downloaded one. An interface so widget tests can fake it.
abstract interface class FileGateway {
  /// A file with one of [extensions] (default: PDF, PNG or JPEG) chosen by the user, or null when they cancel.
  Future<PickedFile?> pick({List<String> extensions = AssignmentLimits.allowedExtensions});

  /// Opens the file with the device's viewer (a new browser tab on the web). False if none could.
  Future<bool> open(String fileName, Uint8List bytes);

  /// Lets the user save the file (system "save as" dialog; a download on the web). False when they cancel.
  Future<bool> save(String fileName, Uint8List bytes);
}

/// The real implementation; opening and saving differ between the phone and the browser (D43).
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
  Future<bool> open(String fileName, Uint8List bytes) => platform.openFile(fileName, bytes);

  @override
  Future<bool> save(String fileName, Uint8List bytes) => platform.saveFile(fileName, bytes);
}
