/// The name of the `cacheStorage` space of a run.
library;

import 'dart:collection';
import 'dart:convert';

import '../../../foundation/ids/stable_uid.dart';

/// The session a run may use: the host it may send cookies to, and how many
/// sign-in permissions had been taken back by then.
typedef RunSession = ({String host, int revocations});

/// Runs with the same name see each other's cached entries, so every part that
/// can change what a page holds is in it: the install and its update, a data
/// wipe, the settings (another key or server is another account) and the web
/// session (a page loaded signed in stays out of runs without it). Empty, a
/// space dropped with the run, for a run that keeps no storage.
String pluginCacheKey({
  required bool persistStorage,
  required String installId,
  required int updatedAt,
  required int storageRev,
  required Map<String, Object?> storedConfig,
  required RunSession? session,
}) {
  if (!persistStorage) return '';
  final settings = jsonEncode(SplayTreeMap.of(storedConfig));
  return [
    installId,
    '$updatedAt',
    '$storageRev',
    stableHashHex([settings], 32),
    if (session == null) '' else '${session.host}:${session.revocations}',
  ].join('|');
}
