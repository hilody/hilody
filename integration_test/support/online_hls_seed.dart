import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/database/state/database_providers.dart';
import 'package:kanaru/src/database/tables.dart';
import 'package:kanaru/src/media/domain/track_id.dart';
import 'package:kanaru/src/online/state/online_data_providers.dart';
import 'package:kanaru/src/plugins/data/store/plugin_row_types.dart';
import 'package:kanaru/src/plugins/domain/install/install_id.dart';
import 'package:kanaru/src/plugins/domain/run/run_outcome.dart';
import 'package:kanaru/src/plugins/state/plugin_store_providers.dart';

import '../../test/online/proxy/support/world_rows.dart';
import '../../test/online/tracks/tracks_test_support.dart';
import '../../test/plugins/data/store_test_support.dart'
    show draftOf, packageOf;
import 'online_hls_harness.dart';

/// Seeds one remote row per id on [install]; returns their ids by locator.
Future<Map<String, TrackId>> seedRemote(
  HlsHarness h,
  String install,
  Map<String, ({String title, Duration length})> tracks,
) async {
  final writer = h.c.read(onlineTrackWriterProvider);
  final out = <String, TrackId>{};
  for (final e in tracks.entries) {
    out[e.key] = (await writer.upsertCards(install, [
      track(e.key, title: e.value.title, duration: e.value.length),
    ])).single;
  }
  return out;
}

/// The fake streaming plugin of the hermetic group.
extension HlsFakePlugin on HlsHarness {
  /// Installs a streaming plugin row `IT <slug>` whose `stream` answers each
  /// item with its HLS playlist on the fake origin.
  Future<String> installFakePlugin(String slug) async {
    final rows = c.read(pluginRowsProvider);
    final db = c.read(appDatabaseProvider);
    final json = streamingWith(name: 'IT $slug', hosts: ['example.com']);
    final scripts = (json['script']! as Map<String, Object?>).values;
    final package = packageOf(json, {
      for (final file in scripts)
        'src/$file': 'function execute(i) { return i; }',
    });
    final url = repoSource.repoUrl!;
    final id = repoInstallId(url, slug);
    final folder = await c.read(pluginFilesProvider).write(id, package);
    await rows.installOrRevive(
      id,
      draftOf(package, folder),
      PluginSource.repo(url, slug),
    );
    await (db.update(db.plugins)..where((t) => t.installId.equals(id))).write(
      PluginsCompanion(consentedHostsJson: Value(jsonEncode(worldHosts))),
    );
    runner.on(id, 'stream', (request, _) {
      final input = request.input! as Map;
      final item = input['id']! as String;
      // A cached answer (no `fresh`) of a stale item is a dead link.
      final stale = staleItems.contains(item) && input['fresh'] != true;
      if (input['fresh'] == true && movedItems.containsKey(item)) {
        movedSeen.add(item);
      }
      final dir = movedSeen.contains(item)
          ? movedItems[item]!
          : (stale ? '$item-stale' : item);
      return RunOk(
        jsonEncode({
          'url': 'https://stream.example.test/$dir/media.m3u8',
          'mimeType': 'application/vnd.apple.mpegurl',
          if (cookieItems.contains(item))
            'headers': {'cookie': 'domand_bid=test'},
        }),
      );
    });
    return id;
  }
}
