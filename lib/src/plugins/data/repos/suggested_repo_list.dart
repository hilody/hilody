import 'dart:convert';
import 'dart:io';

import 'package:logging/logging.dart';

import '../../../foundation/result.dart';
import '../../../platform/data/atomic_file.dart';
import '../../domain/catalog/suggested_repo.dart';
import '../../domain/net/net_policy.dart';
import '../net/fetcher.dart';

final _log = Logger('suggested_repos');

/// The list of suggested repositories on the network, and its last good copy
/// in the cache folder.
class SuggestedRepoList {
  const SuggestedRepoList({required this._fetcher, required this._cache});

  final HttpFetcher _fetcher;
  final File _cache;

  /// The last good list; null when there is none or it no longer reads.
  Future<List<SuggestedRepo>?> cached() async {
    try {
      return parseSuggestedRepos(await _cache.readAsBytes());
    } on FileSystemException {
      return null;
    }
  }

  /// The list at [url], kept for the next start; null when it cannot be
  /// loaded or read, and then the kept one stays as it is. Never throws.
  Future<List<SuggestedRepo>?> fetch(Uri url) async {
    try {
      return await _fetch(url);
    } on Object catch (error) {
      _log.warning('Suggested repositories not loaded: ${error.runtimeType}');
      return null;
    }
  }

  Future<List<SuggestedRepo>?> _fetch(Uri url) async {
    final result = await _fetcher.get(
      url,
      NetPolicy.repo,
      maxBytes: maxSuggestedReposBytes,
    );
    switch (result) {
      case Err(:final error):
        _log.fine('Suggested repositories not loaded: ${error.kind.name}');
        return null;
      case Ok(:final value):
        final list = parseSuggestedRepos(value.bytes);
        if (list == null) return null;
        try {
          // It parsed, so it is valid UTF-8.
          await writeFileAtomic(_cache, utf8.decode(value.bytes));
        } on FileSystemException catch (e) {
          _log.warning('Suggested repositories not kept: ${e.runtimeType}');
        }
        return list;
    }
  }
}
