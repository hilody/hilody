import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/database/state/database_providers.dart';
import 'package:kanaru/src/database/tables.dart';
import 'package:kanaru/src/media/domain/track_id.dart';
import 'package:kanaru/src/online/data/proxy/hls/flat_layout.dart';
import 'package:kanaru/src/online/data/proxy/proxy_paths.dart';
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

/// What the harness reads from the engine and the proxy.
extension HlsReads on HlsHarness {
  /// The flat layout of the playthrough that served the latest open of
  /// [locator], or null (not HLS, or already ended).
  FlatLayout? layoutOf(String locator) {
    final uri = spy.of(locator).lastOrNull?.uri;
    final key = uri == null ? null : canonicalProxyUrl('$uri');
    return key == null ? null : spy.impl.playthroughs.lookup(key)?.hls?.layout;
  }

  /// An mpv number property, or null when it is not set yet.
  Future<double?> number(String name) async {
    try {
      return double.tryParse(await native!.getProperty(name));
    } on Object {
      return null;
    }
  }

  Future<String> text(String name) async {
    try {
      return await native!.getProperty(name);
    } on Object catch (e) {
      return '<${e.runtimeType}>';
    }
  }

  /// `seekable-ranges` of `demuxer-cache-state` in seconds, or null when mpv
  /// does not give them in a form this can read.
  Future<List<({double start, double end})>?> seekableRanges() async {
    try {
      final state = jsonDecode(
        await native!.getProperty('demuxer-cache-state'),
      );
      final ranges = (state as Map)['seekable-ranges'] as List;
      return [
        for (final r in ranges)
          (
            start: ((r as Map)['start'] as num).toDouble(),
            end: (r['end'] as num).toDouble(),
          ),
      ];
    } on Object {
      return null;
    }
  }

  /// The `hls timing` numbers for report tables: `step -> ms`, latest each.
  Map<String, int> timingTable() {
    final out = <String, int>{};
    for (final line in timings) {
      final m = RegExp(r'^hls timing (.*?) (\d+) ms').firstMatch(line);
      if (m != null) out[m.group(1)!] = int.parse(m.group(2)!);
    }
    return out;
  }
}

/// Checks where a settled, paused seek landed. The harness plays through the
/// `null` audio output, which holds a buffer (`ao-null-buffer`, 0.2 s by
/// default in mpv) that a paused `time-pos` does not include: a landing early
/// by up to that buffer is the output's reporting, not the stream. When mpv
/// does not tell the option, or the output is a real one, no slack is allowed. Late by more than
/// [late] or early by more than 0.1 s plus the buffer fails.
Future<void> expectLanded(
  HlsHarness h,
  double timePos,
  double want, {
  double late = 0.1,
}) async {
  // Only the test AO (`null`) buffers; a real output keeps strict +-0.1 s.
  final slack = await h.text('current-ao') == 'null'
      ? double.tryParse(await h.text('options/ao-null-buffer')) ?? 0
      : 0.0;
  final error = timePos - want;
  expect(
    error,
    inInclusiveRange(-(0.1 + slack), late),
    reason:
        'landed $timePos for $want (error $error, ao-null-buffer slack $slack)',
  );
}

/// What [PlayProbe.measureHandOver] saw. [tail] is the part of A's duration
/// that was never played: a tail near 0 with a gap near 0 is gapless; a long
/// tail means the flattened duration (sum of EXTINF) is longer than the audio.
class HandOver {
  const HandOver({
    required this.aLast,
    required this.aDuration,
    required this.gapMs,
  });

  final double aLast;
  final double aDuration;

  /// From A's last observed position to B's first moving position.
  final int gapMs;
  double get tail => aDuration - aLast;

  @override
  String toString() =>
      'A last time-pos $aLast of duration $aDuration (tail ${tail.toStringAsFixed(3)} s); '
      'gap A last position -> B first moving position $gapMs ms';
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
      final item = (request.input! as Map)['id']! as String;
      return RunOk(
        jsonEncode({
          'url': 'https://stream.example.test/$item/media.m3u8',
          'mimeType': 'application/vnd.apple.mpegurl',
        }),
      );
    });
    return id;
  }
}

/// Skipped steps are never silent.
extension HlsSkips on HlsHarness {
  void skip(String step, String reason) {
    skipped.add('$step ($reason)');
    note('SKIPPED $step: $reason');
  }
}
