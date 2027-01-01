import 'dart:io';

import 'package:flutter/services.dart';

import '../../foundation/disk_full.dart';
import '../../foundation/result.dart';
import '../domain/document_picker.dart';
import 'document_channel.dart';

class IosDocumentPicker implements DocumentPicker {
  IosDocumentPicker({MethodChannel? channel})
    : _documents = DocumentChannel(channel);

  final DocumentChannel _documents;

  @override
  Future<PickedDocument?> openDocument(DocumentFilter filter) async {
    final map = await _documents.pick('open', {
      'extensions': filter.extensions,
    });
    if (map == null) return null;
    return PickedDocument(
      name: map['name'] as String,
      handle: map['uri'] as String,
      localPath: map['localPath'] as String?,
    );
  }

  @override
  Future<Result<Uint8List, DocumentError>> read(
    PickedDocument doc, {
    required int maxBytes,
  }) => _documents.read(doc, maxBytes: maxBytes);

  // shortcut: iOS takes the whole document in memory through [read]; copy it
  // piece by piece once import is checked on an iPhone.
  @override
  Future<Result<void, DocumentError>> readFile(
    PickedDocument doc,
    File target, {
    required int maxBytes,
  }) async {
    switch (await read(doc, maxBytes: maxBytes)) {
      case Err(:final error):
        return Err(error);
      case Ok(:final value):
        try {
          await target.writeAsBytes(value, flush: true);
          return const Ok(null);
        } on FileSystemException catch (e) {
          return Err(
            isDiskFull(e) ? DocumentError.noSpace : DocumentError.unreadable,
          );
        }
    }
  }

  @override
  DocumentExport get exportDocument => _export;

  Future<String?> _export(String name, Uint8List bytes) async {
    final map = await _documents.pick('export', {'name': name, 'bytes': bytes});
    return map?['name'] as String?;
  }

  @override
  Future<SaveTarget?> createDocument({
    required String suggestedName,
    DocumentFilter? filter,
  }) async =>
      throw const DocumentPickerException(DocumentPickerFailure.unavailable);

  @override
  Future<Result<void, DocumentError>> write(
    SaveTarget target,
    Uint8List bytes,
  ) async => const Err(DocumentError.unsupported);

  // shortcut: iOS takes the whole file in memory through [exportDocument] and
  // nothing reads it back; stream and verify it once iPhone export is checked
  // on a device.
  @override
  Future<Result<void, DocumentError>> writeFile(
    SaveTarget target,
    File source,
  ) async => const Err(DocumentError.unsupported);

  @override
  Future<bool> discard(SaveTarget target) async => true;
}
