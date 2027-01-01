import 'dart:io';
import 'dart:typed_data';

import '../../foundation/result.dart';

/// Which documents a picker offers: a label plus extensions (no dot, any
/// case) and MIME types. Providers often report a wrong MIME type, so the
/// extensions are the final check.
class DocumentFilter {
  const DocumentFilter({
    required this.label,
    required this.extensions,
    this.mimeTypes = const [],
  });

  final String label;
  final List<String> extensions;
  final List<String> mimeTypes;

  /// True when [name] ends with one of [extensions] (case-insensitive).
  bool matchesName(String name) {
    final dot = name.lastIndexOf('.');
    if (dot < 0 || dot == name.length - 1) return false;
    final ext = name.substring(dot + 1).toLowerCase();
    return extensions.any((e) => e.toLowerCase() == ext);
  }
}

/// Filter for picking or saving a JSON file.
DocumentFilter jsonDocumentFilter({String label = 'JSON'}) => DocumentFilter(
  label: label,
  extensions: const ['json'],
  mimeTypes: const ['application/json'],
);

/// A document the user picked.
class PickedDocument {
  const PickedDocument({
    required this.name,
    required this.handle,
    this.localPath,
  });

  /// Display name with extension.
  final String name;

  /// Absolute filesystem path when known (Linux: always; iOS: resolved file URL; Android: only for
  /// providers whose ids map to a path, else null).
  final String? localPath;

  /// Linux: the path. Android: the content URI. iOS: a scoped URL key. Opaque for callers.
  final String handle;
}

/// Saves a complete file and returns its final name, or null on cancellation.
/// Dialog failures throw [DocumentPickerException].
typedef DocumentExport = Future<String?> Function(String name, Uint8List bytes);

sealed class DocumentDestination {
  const DocumentDestination();
}

/// The system will choose the destination after the file has been written.
final class ExportCopy extends DocumentDestination {
  const ExportCopy(this.suggestedName);
  final String suggestedName;
}

/// A place the user chose to save a document at.
final class SaveTarget extends DocumentDestination {
  const SaveTarget({
    required this.name,
    required this.handle,
    this.localPath,
    this.exists = false,
    this.hadContent = false,
  });

  /// Final display name (the provider may have renamed it on a collision).
  final String name;
  final String? localPath;
  final String handle;

  /// True when a file is already there and the app has to ask before it is
  /// replaced (Linux only; the Android dialog asks by itself).
  final bool exists;

  /// Android only: the dialog answered a document that already held something,
  /// or whose size is unknown (the user chose to overwrite it). [DocumentPicker.
  /// discard] never deletes such a document.
  final bool hadContent;
}

enum DocumentError {
  /// Not a regular file, missing, or of the wrong type.
  notAFile,

  /// Bigger than the allowed size.
  tooLarge,

  /// Reading failed (permission, vanished, I/O).
  unreadable,

  /// Writing failed.
  unwritable,

  /// Writing failed because the storage is full.
  noSpace,

  /// [DocumentPicker.writeFile] failed before it touched the target.
  notOpened,

  /// No picker on this platform.
  unsupported,
}

enum DocumentPickerFailure {
  /// Another dialog of the app is still open.
  busy,

  /// The system dialog is missing or could not start.
  unavailable,

  /// The dialog or the provider failed.
  failed,
}

/// Thrown by [DocumentPicker.openDocument] / [DocumentPicker.createDocument]
/// for every dialog failure, so callers never meet a platform exception.
class DocumentPickerException implements Exception {
  const DocumentPickerException(this.failure, [this.message]);

  final DocumentPickerFailure failure;
  final String? message;

  @override
  String toString() => 'DocumentPickerException(${failure.name}, $message)';
}

/// Opens and creates single user documents through the system dialogs.
abstract interface class DocumentPicker {
  /// On iOS use this instead of [createDocument] followed by [write].
  DocumentExport? get exportDocument;

  /// Shows the open dialog; null when cancelled. Throws
  /// [DocumentPickerException] when the dialog fails (never on Linux: busy).
  ///
  /// The picker does not enforce [filter] (dialogs treat it as a hint): the
  /// caller checks `filter.matchesName(doc.name)` and treats a mismatch as
  /// [DocumentError.notAFile].
  Future<PickedDocument?> openDocument(DocumentFilter filter);

  /// Shows the save dialog; null when cancelled. Throws
  /// [DocumentPickerException] like [openDocument].
  ///
  /// With [filter], Linux appends `.<first extension>` unless the typed name
  /// already ends in one of its extensions, then reports `exists`, `name` and
  /// `handle` of that final path. On Android the MIME type comes from the
  /// extension of [suggestedName] and the provider picks the final name. The
  /// dialog can also answer a document that was already there
  /// ([SaveTarget.hadContent]).
  Future<SaveTarget?> createDocument({
    required String suggestedName,
    DocumentFilter? filter,
  });

  /// Reads at most [maxBytes]; more is [DocumentError.tooLarge].
  Future<Result<Uint8List, DocumentError>> read(
    PickedDocument doc, {
    required int maxBytes,
  });

  /// Copies [doc] into [target], a file of the app, piece by piece, so a large
  /// document is never whole in memory (iOS excepted). More than [maxBytes] is
  /// [DocumentError.tooLarge]; a full storage is [DocumentError.noSpace]. After
  /// an error [target] may hold half a file: the caller removes it.
  Future<Result<void, DocumentError>> readFile(
    PickedDocument doc,
    File target, {
    required int maxBytes,
  });

  /// Replaces the content of [target] with [bytes].
  Future<Result<void, DocumentError>> write(SaveTarget target, Uint8List bytes);

  /// Copies [source] into [target] piece by piece, reads the result back and
  /// compares the two, so `Ok` means the target holds the same bytes.
  ///
  /// After an error the caller [discard]s the target: on Android it may hold
  /// half a file, unless the error is [DocumentError.notOpened]. A target with
  /// [SaveTarget.hadContent] has lost its old content then and stays, so the
  /// caller says that it is damaged. Linux never shows half a file under the
  /// target's name. iOS has no such write ([exportDocument] takes the whole
  /// file).
  Future<Result<void, DocumentError>> writeFile(SaveTarget target, File source);

  /// Gives up a target: Android deletes the document the dialog made, Linux
  /// does nothing (nothing exists until a write ends well). A document with
  /// [SaveTarget.hadContent] is never deleted. False when a document the dialog
  /// made is still there and could not be deleted.
  Future<bool> discard(SaveTarget target);
}
