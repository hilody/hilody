import 'dart:io';

import 'package:flutter/services.dart';
import 'package:logging/logging.dart';

import '../../foundation/result.dart';
import '../domain/document_picker.dart';
import 'document_channel.dart';
import 'media_store/media_store_channel_client.dart';

final _log = Logger('platform.documents');

const _externalStorageAuthority = 'com.android.externalstorage.documents';
const _downloadsAuthority = 'com.android.providers.downloads.documents';

/// Filesystem path of a SAF document, or null when the provider does not
/// expose one (`msf:`, `home:`, media, cloud, unknown authorities).
///
/// - external storage: `primary:Music/x.m3u8` -> `<primaryRoot>/Music/x.m3u8`,
///   `ABCD-1234:x` -> `/storage/ABCD-1234/x`; split on the first `:`.
/// - downloads: `raw:/storage/...` -> that path.
String? documentPathOf(
  String authority,
  String documentId,
  String primaryRoot,
) {
  final colon = documentId.indexOf(':');
  if (colon <= 0) return null;
  final volume = documentId.substring(0, colon);
  final rest = documentId.substring(colon + 1);
  final String? path;
  switch (authority) {
    case _externalStorageAuthority:
      if (volume == 'home') {
        path = null;
      } else if (volume == 'primary') {
        path = rest.replaceAll(RegExp('^/+'), '').isEmpty
            ? primaryRoot
            : '$primaryRoot/${rest.replaceAll(RegExp('^/+'), '')}';
      } else {
        path = rest.isEmpty ? '/storage/$volume' : '/storage/$volume/$rest';
      }
    case _downloadsAuthority:
      path = volume == 'raw' && rest.startsWith('/') ? rest : null;
    default:
      path = null;
  }
  if (path == null || path.split('/').contains('..')) return null;
  return path;
}

/// Android picker over the `hilody/documents` channel (SAF: one document at
/// a time, no storage permission, no persisted grant).
class AndroidDocumentPicker implements DocumentPicker {
  AndroidDocumentPicker({
    MethodChannel? channel,
    Future<String> Function()? primaryRoot,
  }) : _channel = channel ?? const MethodChannel(channelName),
       _primaryRoot = primaryRoot ?? MediaStoreChannelClient().primaryRoot;

  static const channelName = DocumentChannel.name;

  final MethodChannel _channel;
  late final _documents = DocumentChannel(_channel);

  @override
  Future<Result<Uint8List, DocumentError>> read(
    PickedDocument doc, {
    required int maxBytes,
  }) => _documents.read(doc, maxBytes: maxBytes);

  @override
  Future<Result<void, DocumentError>> readFile(
    PickedDocument doc,
    File target, {
    required int maxBytes,
  }) async {
    try {
      // Only the path crosses the channel, as in [writeFile].
      await _channel.invokeMethod<void>('readFile', {
        'uri': doc.handle,
        'path': target.path,
        'max': maxBytes,
      });
      return const Ok(null);
    } on PlatformException catch (e) {
      _log.warning('readFile failed: ${e.code} ${e.details ?? ''}');
      return Err(switch (e.code) {
        'too_large' => DocumentError.tooLarge,
        'no_space' => DocumentError.noSpace,
        'not_found' => DocumentError.notAFile,
        _ => DocumentError.unreadable,
      });
    } on MissingPluginException {
      return const Err(DocumentError.unsupported);
    }
  }

  final Future<String> Function() _primaryRoot;

  @override
  DocumentExport? get exportDocument => null;

  @override
  Future<PickedDocument?> openDocument(DocumentFilter filter) async {
    final map = await _documents.pick('open', {
      'mimeTypes': _mimeTypesFor(filter),
    });
    if (map == null) return null;
    final uri = _stringOrNull(map['uri']);
    if (uri == null || uri.isEmpty) {
      throw const DocumentPickerException(
        DocumentPickerFailure.failed,
        'missing uri',
      );
    }
    final name = _stringOrNull(map['name']) ?? uri;
    return PickedDocument(
      name: name,
      handle: uri,
      localPath: await _pathOf(map),
    );
  }

  /// The MIME types offered for [filter]. Providers often report a file as
  /// `application/octet-stream`, so that one is always added. Playlist and
  /// plain-text types are added only for a playlist filter (it lists `m3u` /
  /// `m3u8`): offering them to every dialog would show `.m3u` and `.txt`
  /// files in, say, the font picker. The caller checks the name anyway.
  static List<String> _mimeTypesFor(DocumentFilter filter) {
    final isPlaylist = filter.extensions
        .map((e) => e.toLowerCase())
        .any((e) => e == 'm3u' || e == 'm3u8');
    // A set keeps the order and drops a type the filter already lists.
    return {
      ...filter.mimeTypes,
      if (isPlaylist) ...[
        'audio/x-mpegurl',
        'audio/mpegurl',
        'application/vnd.apple.mpegurl',
        'text/plain',
      ],
      'application/octet-stream',
    }.toList();
  }

  @override
  Future<SaveTarget?> createDocument({
    required String suggestedName,
    DocumentFilter? filter,
  }) async {
    final map = await _documents.pick('create', {'name': suggestedName});
    if (map == null) return null;
    final uri = _stringOrNull(map['uri']);
    if (uri == null || uri.isEmpty) {
      throw const DocumentPickerException(
        DocumentPickerFailure.failed,
        'missing uri',
      );
    }
    return SaveTarget(
      name: _stringOrNull(map['displayName']) ?? suggestedName,
      handle: uri,
      localPath: await _pathOf(map),
      // No answer counts as content: better an empty file left than one lost.
      hadContent: map['hadContent'] != false,
    );
  }

  @override
  Future<Result<void, DocumentError>> write(
    SaveTarget target,
    Uint8List bytes,
  ) async {
    try {
      await _channel.invokeMethod<void>('write', {
        'uri': target.handle,
        'bytes': bytes,
      });
      return const Ok(null);
    } on PlatformException {
      return const Err(DocumentError.unwritable);
    } on MissingPluginException {
      return const Err(DocumentError.unsupported);
    }
  }

  @override
  Future<Result<void, DocumentError>> writeFile(
    SaveTarget target,
    File source,
  ) async {
    try {
      // Only the path crosses the channel: the file may be far too large for it.
      await _channel.invokeMethod<void>('writeFile', {
        'uri': target.handle,
        'path': source.path,
      });
      return const Ok(null);
    } on PlatformException catch (e) {
      // The code and the exception class only: a message can hold a uri.
      _log.warning('writeFile failed: ${e.code} ${e.details ?? ''}');
      return Err(switch (e.code) {
        'no_space' => DocumentError.noSpace,
        // `busy`: refused before the document was touched.
        'not_opened' || 'busy' => DocumentError.notOpened,
        _ => DocumentError.unwritable,
      });
    } on MissingPluginException {
      return const Err(DocumentError.unsupported);
    }
  }

  @override
  Future<bool> discard(SaveTarget target) async {
    // It was the user's before the dialog: not ours to delete.
    if (target.hadContent) return true;
    try {
      return await _channel.invokeMethod<bool>('discard', {
            'uri': target.handle,
          }) ??
          false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      // No native side, so no document either.
      return true;
    }
  }

  Future<String?> _pathOf(Map<Object?, Object?> map) async {
    final authority = _stringOrNull(map['authority']);
    final id = _stringOrNull(map['documentId']);
    if (authority == null || id == null) return null;
    try {
      return documentPathOf(authority, id, await _primaryRoot());
    } on MediaStoreException {
      return null;
    }
  }

  static String? _stringOrNull(Object? value) => value is String ? value : null;
}
