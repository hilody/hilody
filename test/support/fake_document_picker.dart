import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/platform/domain/document_picker.dart';

/// Strict [DocumentPicker]: a member whose handler the test did not set
/// records itself in [unexpectedCalls] and throws [StateError]. A tear-down
/// check registered by the constructor fails the test when [unexpectedCalls]
/// is not empty, even if the app caught the error. Build it inside a test or
/// `setUp`: outside one `addTearDown` is a usage error, and in `setUpAll` the
/// failure lands on `(tearDownAll)`, charged to the group.
///
/// Handlers: [onOpen], [onCreate], [onRead], [onReadFile], [onWrite], [onWriteFile],
/// [onDiscard] (which answers [discardResult]). The
/// plain fake never enforces `maxBytes`: [onRead] returns what its handler
/// returns, so a test can prove the app's own size cap with a reader that
/// ignores the limit. [FakeDocumentPicker.inMemory] is the in-memory picker
/// that honours the real contract (missing file, `tooLarge`).
///
/// Every enabled call is recorded before its handler runs: [opens],
/// [openFilter], [suggestedName], [createFilter], [reads], [lastMaxBytes],
/// [discarded]; [writes] holds the writes whose handler returned `Ok`.
// reuse-ok: test-fake: the shared fake
class FakeDocumentPicker implements DocumentPicker {
  FakeDocumentPicker() {
    addTearDown(verifyNoUnexpectedCalls);
  }

  /// Reads, writes and discards in memory; open and create stay strict.
  /// `readFile` writes the bytes of the handle to its target.
  /// [files] by handle (fill with [put]); a missing handle is `unreadable`,
  /// a file over `maxBytes` is `tooLarge` (the real picker's contract).
  /// [writeResult] other than `Ok` records nothing; [writeThrows] is thrown
  /// by `write`.
  FakeDocumentPicker.inMemory() {
    addTearDown(verifyNoUnexpectedCalls);
    onRead = (doc, maxBytes) async {
      final bytes = files[doc.handle];
      if (bytes == null) return const Err(DocumentError.unreadable);
      if (bytes.length > maxBytes) return const Err(DocumentError.tooLarge);
      return Ok(bytes);
    };
    onReadFile = (doc, target, maxBytes) async {
      final bytes = files[doc.handle];
      if (bytes == null) return const Err(DocumentError.unreadable);
      if (bytes.length > maxBytes) return const Err(DocumentError.tooLarge);
      target.writeAsBytesSync(bytes);
      return const Ok(null);
    };
    onWrite = (target, bytes) async {
      if (writeThrows != null) throw writeThrows!;
      return writeResult;
    };
    onWriteFile = (target, source) async {
      if (writeThrows != null) throw writeThrows!;
      return writeResult;
    };
    onDiscard = (target) async {};
  }

  Future<PickedDocument?> Function(DocumentFilter filter)? onOpen;
  Future<SaveTarget?> Function(String suggestedName, DocumentFilter? filter)?
  onCreate;
  Future<Result<Uint8List, DocumentError>> Function(
    PickedDocument doc,
    int maxBytes,
  )?
  onRead;
  Future<Result<void, DocumentError>> Function(
    PickedDocument doc,
    File target,
    int maxBytes,
  )?
  onReadFile;
  Future<Result<void, DocumentError>> Function(
    SaveTarget target,
    Uint8List bytes,
  )?
  onWrite;
  Future<Result<void, DocumentError>> Function(SaveTarget target, File source)?
  onWriteFile;
  Future<void> Function(SaveTarget target)? onDiscard;

  /// Set to act like iOS: the app exports through this and never asks where.
  DocumentExport? onExport;
  bool discardResult = true;

  // In-memory state (used by `inMemory()`).
  final Map<String, Uint8List> files = {};
  Result<void, DocumentError> writeResult = const Ok(null);
  Object? writeThrows;

  void put(String handle, String text) =>
      files[handle] = Uint8List.fromList(utf8.encode(text));

  int opens = 0;
  DocumentFilter? openFilter;
  String? suggestedName;
  DocumentFilter? createFilter;
  int reads = 0;
  int? lastMaxBytes;
  final List<({SaveTarget target, String text})> writes = [];
  final List<SaveTarget> discarded = [];

  /// Members called while no handler was set.
  final List<String> unexpectedCalls = [];

  String? get lastText => writes.isEmpty ? null : writes.last.text;

  /// Fails with a [TestFailure] when a strict member was called.
  void verifyNoUnexpectedCalls() {
    if (unexpectedCalls.isNotEmpty) {
      throw TestFailure(
        'FakeDocumentPicker called without a handler: '
        '${unexpectedCalls.join(', ')}',
      );
    }
  }

  Never _strict(String member) {
    unexpectedCalls.add(member);
    throw StateError('$member not stubbed');
  }

  @override
  DocumentExport? get exportDocument => onExport;

  @override
  Future<PickedDocument?> openDocument(DocumentFilter filter) async {
    final handler = onOpen ?? _strict('openDocument');
    opens++;
    openFilter = filter;
    return handler(filter);
  }

  @override
  Future<SaveTarget?> createDocument({
    required String suggestedName,
    DocumentFilter? filter,
  }) async {
    final handler = onCreate ?? _strict('createDocument');
    this.suggestedName = suggestedName;
    createFilter = filter;
    return handler(suggestedName, filter);
  }

  @override
  Future<Result<Uint8List, DocumentError>> read(
    PickedDocument doc, {
    required int maxBytes,
  }) async {
    final handler = onRead ?? _strict('read');
    reads++;
    lastMaxBytes = maxBytes;
    return handler(doc, maxBytes);
  }

  @override
  Future<Result<void, DocumentError>> readFile(
    PickedDocument doc,
    File target, {
    required int maxBytes,
  }) async {
    final handler = onReadFile ?? _strict('readFile');
    lastMaxBytes = maxBytes;
    return handler(doc, target, maxBytes);
  }

  @override
  Future<Result<void, DocumentError>> write(
    SaveTarget target,
    Uint8List bytes,
  ) async {
    final handler = onWrite ?? _strict('write');
    final result = await handler(target, bytes);
    if (result is Ok) {
      writes.add((target: target, text: utf8.decode(bytes)));
    }
    return result;
  }

  @override
  Future<Result<void, DocumentError>> writeFile(
    SaveTarget target,
    File source,
  ) async {
    final handler = onWriteFile ?? _strict('writeFile');
    return handler(target, source);
  }

  @override
  Future<bool> discard(SaveTarget target) async {
    final handler = onDiscard ?? _strict('discard');
    discarded.add(target);
    await handler(target);
    return discardResult;
  }
}
