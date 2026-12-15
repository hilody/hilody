import 'dart:convert';
import 'dart:io';

import 'package:logging/logging.dart';
import 'package:xml/xml_events.dart';

import '../../domain/cloud/remote_entry.dart';
import '../../domain/cloud/source_error.dart';

final class DavLimit implements Exception {
  const DavLimit();
}

void logDavLimit() => _log.warning('listing_limit');

const invalidDav = SourceError(SourceErrorKind.protocol);
final _log = Logger('WebDav');

final class DavItem {
  const DavItem(this.entry, this.folder, this.folderCount, this.fileCount);
  final RemoteEntry entry;
  final bool folder;
  final int? folderCount;
  final int? fileCount;
  String get key => entry.locator;
}

String? _relative(Uri root, String href, String requested) {
  final prefix = requested.split('/').takeWhile((s) => s == '..').length;
  if (prefix > root.pathSegments.length) throw invalidDav;
  final uri = root
      .replace(
        pathSegments: [
          ...root.pathSegments,
          if (requested.isNotEmpty) ...requested.split('/'),
          '',
        ],
      )
      .resolve(href);
  if (uri.userInfo.isNotEmpty ||
      uri.hasQuery ||
      uri.hasFragment ||
      uri.scheme != root.scheme ||
      !uri.hasAuthority ||
      uri.origin != root.origin) {
    return null;
  }
  final base = root.pathSegments
      .take(root.pathSegments.length - prefix)
      .toList();
  final parts = uri.pathSegments.toList();
  if (parts.lastOrNull == '') parts.removeLast();
  if (parts.length < base.length) return null;
  for (var i = 0; i < base.length; i++) {
    if (parts[i] != base[i]) return null;
  }
  if (parts.any(
    (p) =>
        p.isEmpty || p == '.' || p == '..' || p.contains(RegExp(r'[/\\\x00]')),
  )) {
    return null;
  }
  return [...List.filled(prefix, '..'), ...parts.skip(base.length)].join('/');
}

DavItem _item(String key, Map<String, String> props, bool slash) {
  final etag = props['getetag']
      ?.replaceFirst(RegExp(r'^W/'), '')
      .replaceAll('"', '');
  DateTime? modified;
  try {
    if (props['getlastmodified'] case final date?) {
      modified = HttpDate.parse(date);
    }
  } on HttpException {
    /* Optional on some NAS devices. */
  }
  int? number(String name) => int.tryParse(props[name] ?? '');
  return DavItem(
    RemoteEntry(
      locator: key,
      name: key.split('/').last,
      etag: etag == '' ? null : etag,
      fileId: props['fileid'] == '' ? null : props['fileid'],
      modifiedAt: modified,
      size: number('getcontentlength') ?? number('size'),
    ),
    props.containsKey('collection') || slash,
    number('contained-folder-count'),
    number('contained-file-count'),
  );
}

// xml decodes each text event separately. Keep split entities together.
Stream<String> _xmlChunks(Stream<String> input) async* {
  var carry = '';
  await for (final chunk in input) {
    final text = carry + chunk;
    final start = text.lastIndexOf('&');
    if (start >= 0 &&
        text.length - start <= 16 &&
        !text.contains(';', start) &&
        !text.contains('<', start)) {
      carry = text.substring(start);
      if (start > 0) yield text.substring(0, start);
    } else {
      carry = '';
      yield text;
    }
  }
  if (carry.isNotEmpty) yield carry;
}

/// Keep only the current response. A failed property group must never
/// overwrite values from a successful group in the same multistatus.
Stream<DavItem> parsePropfind(
  Stream<List<int>> body,
  Uri root, {
  String requested = '',
  bool infinity = false,
}) async* {
  var bytes = 0;
  final chunks = body.map((chunk) {
    bytes += chunk.length;
    if (!infinity && bytes > 32 * 1024 * 1024) throw const DavLimit();
    return chunk;
  });
  final stack = <String>[];
  final props = <String, String>{}, group = <String, String>{};
  var closed = false;
  String? href;
  String? status;
  var value = StringBuffer();
  try {
    await for (final events in _xmlChunks(
      chunks.transform(utf8.decoder),
    ).toXmlEvents()) {
      for (final e in events) {
        if (e is XmlDoctypeEvent) throw invalidDav;
        if (e is XmlTextEvent || e is XmlCDATAEvent) {
          final text = e is XmlTextEvent ? e.value : (e as XmlCDATAEvent).value;
          if (stack.isEmpty && text.trim().isNotEmpty) throw invalidDav;
          if (value.length + text.length > 65536) throw const DavLimit();
          value.write(text);
          continue;
        }
        if (e is XmlStartElementEvent) {
          final name = e.name.split(':').last;
          if (stack.length >= 64) throw const DavLimit();
          if (closed || (stack.isEmpty && name != 'multistatus')) {
            throw invalidDav;
          }
          stack.add(e.name);
          if (stack.length == 2 && name == 'response') {
            href = null;
            props.clear();
          }
          if (stack.length == 3 && name == 'propstat') {
            group.clear();
            status = null;
          }
          value = StringBuffer();
          if (!e.isSelfClosing) continue;
        } else if (e is XmlEndElementEvent) {
          if (stack.isEmpty || stack.last != e.name) throw invalidDav;
        } else {
          continue;
        }
        final name = stack.removeLast().split(':').last;
        final text = value.toString().trim();
        if (stack.isEmpty) {
          closed = true;
        } else if (stack.length == 1 && name == 'response') {
          if (href == null || href.isEmpty || props.isEmpty) throw invalidDav;
          final key = _relative(root, href, requested);
          if (key == null) {
            _log.fine('href_outside_root');
          } else {
            yield _item(key, props, href.endsWith('/'));
          }
        } else if (stack.length == 2 && name == 'href') {
          href = text;
        } else if (stack.length == 2 && name == 'status') {
          final code = int.tryParse(text.split(' ').elementAtOrNull(1) ?? '');
          if (code != 200) {
            if (href == null || _relative(root, href, requested) != requested) {
              throw invalidDav;
            }
            throw SourceError.fromStatus(code ?? 500);
          }
        } else if (stack.length == 2 && name == 'propstat') {
          if (status == '200') props.addAll(group);
        } else if (stack.length == 3 && name == 'status') {
          status = text.split(' ').elementAtOrNull(1);
        } else if (stack.length == 4 && stack.last.split(':').last == 'prop' ||
            stack.length == 5 &&
                name == 'collection' &&
                stack.last.split(':').last == 'resourcetype') {
          group[name] = text;
        }
      }
    }
    if (!closed || stack.isNotEmpty) throw invalidDav;
  } on DavLimit {
    rethrow;
  } on SourceError {
    rethrow;
  } on Exception {
    throw invalidDav;
  }
}
