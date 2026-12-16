import 'package:flutter/services.dart';

import '../../foundation/result.dart';
import '../domain/document_picker.dart';

/// Shared protocol for the native Android and iOS document pickers.
class DocumentChannel {
  DocumentChannel([MethodChannel? channel])
    : _channel = channel ?? const MethodChannel(name);

  static const name = 'hilody/documents';
  final MethodChannel _channel;

  Future<Result<Uint8List, DocumentError>> read(
    PickedDocument doc, {
    required int maxBytes,
  }) async {
    try {
      final bytes = await _channel.invokeMethod<Uint8List>('read', {
        'uri': doc.handle,
        'max': maxBytes,
      });
      if (bytes == null) return const Err(DocumentError.unreadable);
      if (bytes.length > maxBytes) return const Err(DocumentError.tooLarge);
      return Ok(bytes);
    } on PlatformException catch (e) {
      return Err(switch (e.code) {
        'too_large' => DocumentError.tooLarge,
        'not_found' => DocumentError.notAFile,
        _ => DocumentError.unreadable,
      });
    } on MissingPluginException {
      return const Err(DocumentError.unsupported);
    }
  }

  Future<Map<Object?, Object?>?> pick(
    String method,
    Map<String, Object?> args,
  ) async {
    try {
      return await _channel.invokeMapMethod<Object?, Object?>(method, args);
    } on PlatformException catch (e) {
      throw DocumentPickerException(switch (e.code) {
        'busy' => DocumentPickerFailure.busy,
        'unavailable' => DocumentPickerFailure.unavailable,
        _ => DocumentPickerFailure.failed,
      }, e.message);
    } on MissingPluginException catch (e) {
      throw DocumentPickerException(
        DocumentPickerFailure.unavailable,
        e.message,
      );
    }
  }
}
