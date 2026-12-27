import 'dart:io';

import 'package:flutter/services.dart';
import 'package:logging/logging.dart';

import '../../foundation/ids/ulid.dart';
import '../domain/device_id.dart';
import 'atomic_file.dart';

/// Device id kept in `<dataDir>/device_id`, outside the database.
class FileDeviceId implements DeviceIdSource {
  FileDeviceId(this._file);

  final File _file;

  @override
  Future<String> load() async {
    try {
      if (await _file.exists()) {
        final id = (await _file.readAsString()).trim();
        if (isUlid(id)) return id;
      }
    } on FileSystemException {
      // Unreadable: replace below.
    }
    final id = newUlid();
    await _file.parent.create(recursive: true);
    await writeFileAtomic(_file, id);
    return id;
  }
}

/// iOS puts Application Support in its backups and device transfers: asks the
/// system to leave [file] out, as the Android backup rules do with the id, so a
/// restored phone is a new install. Never fails the start.
Future<void> excludeFromBackup(File file) async {
  try {
    await const MethodChannel('hilody/documents')
        .invokeMethod<void>('excludeFromBackup', {'path': file.path});
  } on Object catch (e) {
    Logger('platform.deviceId').warning('Backup exclusion failed: $e');
  }
}
