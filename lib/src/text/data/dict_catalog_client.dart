import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../../foundation/async/cancel_token.dart';
import '../../platform/data/atomic_file.dart';
import '../../plugins/data/net/fetcher.dart';
import '../../plugins/domain/net/net_policy.dart';
import '../../plugins/domain/net/fetch_failure.dart';
import '../../rust/api/text.dart' as native;
import '../domain/dict_status.dart';
import '../domain/romanizer.dart';

/// On-disk format this build's engine accepts.
int dictionaryFormatVersion() => native.dictionaryFormatVersion();

const _prefix = 'https://github.com/hilody/hilody/releases/download/dicts-';
const _catalog = '${_prefix}v1/dicts.json';
final _id = RegExp(r'^[a-zA-Z0-9_-]{1,80}$');
final _hash = RegExp(r'^[a-fA-F0-9]{64}$');

// The rest of a package URL: `<tag suffix>/<file>`, nothing that a server or
// client could read as another path.
final _asset = RegExp(r'^[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$');

bool validDictId(String value) => _id.hasMatch(value);

typedef _Catalog = ({int sequence, Map<ReadingLang, DictEntry> entries});
typedef DictEntry = ({
  String id,
  ReadingLang language,
  Uri url,
  int sizeBytes,
  int unpackedBytes,
  String sha256,
  String licence,
});
typedef VerifyCatalog = Future<bool> Function({
  required List<int> json,
  required List<int> sig,
});

/// Only freshly verified bytes may supply a download URL. The local cache
/// supplies display sizes only, so opening settings needs neither Rust nor HTTP.
class DictCatalogClient {
  DictCatalogClient({
    required this.fetcher,
    required this.cache,
    required this.formatVersion,
    this.verify = native.verifyCatalog,
  });

  final HttpFetcher fetcher;
  final File cache;

  /// Asked only while reading a catalog: it calls into the native library.
  final int Function() formatVersion;
  final VerifyCatalog verify;

  Map<ReadingLang, DictEntry> cached() => _cached()?.entries ?? {};

  _Catalog? _cached() {
    try {
      return _parse(cache.readAsBytesSync());
    } on FileSystemException {
      return null;
    } on FormatException {
      return null;
    }
  }

  Future<Uint8List> _fetch(String url, int cap, CancelToken token) async {
    if (token.isCancelled) throw DictErrorKind.cancelled;
    final result = await fetcher.get(
      Uri.parse(url),
      // Small files under the 20 s total limit: this runs inside the queue.
      NetPolicy.package,
      maxBytes: cap,
      cancel: token,
    );
    return result.fold(
      (r) => r.bytes,
      (e) => throw (e.kind == FetchFailureKind.tooLarge && url.endsWith('.sig')
          ? DictErrorKind.signature
          : DictErrorKind.network),
    );
  }

  Future<Map<ReadingLang, DictEntry>> refresh(CancelToken token) async {
    final bytes = await _fetch(_catalog, 1024 * 1024, token);
    final sig = await _fetch('$_catalog.sig', 64, token);
    if (token.isCancelled) throw DictErrorKind.cancelled;
    if (sig.length != 64 || !await verify(json: bytes, sig: sig)) {
      throw DictErrorKind.signature;
    }
    if (token.isCancelled) throw DictErrorKind.cancelled;
    final fresh = _parse(bytes);
    // An old catalog keeps a valid signature; replaying it must not downgrade.
    if (fresh.sequence < (_cached()?.sequence ?? 0)) {
      throw DictErrorKind.signature;
    }
    await writeFileAtomic(cache, utf8.decode(bytes));
    return fresh.entries;
  }

  _Catalog _parse(Uint8List bytes) {
    final data = jsonDecode(utf8.decode(bytes));
    if (data case {
      'version': 1,
      'sequence': final int sequence && > 0,
      'dicts': final List<dynamic> items,
    }) {
      final entries = <ReadingLang, DictEntry>{};
      for (final item in items) {
        if (item case {
          'id': final String id,
          'language': final String code,
          'format_version': final int version,
          'sizeBytes': final int size,
          'unpackedBytes': final int unpacked,
          'url': final String url,
          'sha256': final String sha,
          'licence': final String licence,
        }) {
          final lang = switch (code) {
            'ja' => ReadingLang.ja,
            'zh' => ReadingLang.zh,
            _ => null,
          };
          final uri = Uri.tryParse(url);
          if (lang == null ||
              version != formatVersion() ||
              !validDictId(id) ||
              !_hash.hasMatch(sha) ||
              uri == null ||
              !url.startsWith(_prefix) ||
              !_asset.hasMatch(url.substring(_prefix.length)) ||
              url.contains('..') ||
              size <= 0 ||
              size > NetPolicy.dictionary.maxBytes ||
              unpacked <= 0 ||
              unpacked > 256 * 1024 * 1024) {
            continue;
          }
          entries[lang] = (
            id: id,
            language: lang,
            url: uri,
            sizeBytes: size,
            unpackedBytes: unpacked,
            sha256: sha.toLowerCase(),
            licence: licence,
          );
        }
      }
      return (sequence: sequence, entries: entries);
    }
    throw const FormatException('dictionary catalog');
  }
}
