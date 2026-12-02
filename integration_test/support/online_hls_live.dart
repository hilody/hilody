import 'dart:io';

import 'package:flutter/widgets.dart' show Size;
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/foundation/result.dart';
import 'package:kanaru/src/online/domain/contract/online_card.dart';
import 'package:kanaru/src/plugins/domain/catalog/repo_url.dart';
import 'package:kanaru/src/plugins/domain/install/install_result.dart';
import 'package:kanaru/src/plugins/domain/install/repo_results.dart';
import 'package:kanaru/src/plugins/state/plugin_actions_provider.dart';
import 'package:kanaru/src/plugins/state/plugin_services_provider.dart';
import 'package:kanaru/src/plugins/state/plugin_store_providers.dart';

import 'online_hls_harness.dart';
import 'online_hls_live_steps.dart';
import 'online_hls_probe.dart';

const _repository = 'http://localhost:8765/plugins.json';
const _queries = [
  'Blinding Lights cover',
  'Shape of You remix',
  'Someone Like You piano',
  'lofi hip hop',
];
const _mixQuery = 'deep house mix 1 hour';

/// The real SoundCloud plugin from the served plugins clone, on the real
/// network: finds a track that opens as HLS, prints the open timing and the
/// init box types, plays 20 s, seeks to 70 %, goes next; then a long mix with
/// far seeks and a gapless hand-over between two HLS tracks. Every
/// `[online-hls-it]` line is for the report.
Future<void> hlsLive(WidgetTester tester) async {
  if (Platform.isLinux) {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1400, 900);
    addTearDown(tester.view.reset);
  }
  final h = await HlsHarness.start(tester);
  final c = h.c;
  // The user's own SoundCloud (installed from another repository, or a Free
  // limit of one streaming plugin) is reused, never replaced or removed.
  final own = (await c.read(pluginRowsProvider).live())
      .where((r) => r.name.toLowerCase().contains('soundcloud'))
      .firstOrNull;
  if (own != null) {
    h.note('SoundCloud is already installed: using it as it is');
    await _session(tester, h, own.installId);
    _summary(h);
    return;
  }
  final services = c.read(pluginServicesProvider);
  final added = await services.repos.add(_repository);
  final int repoId;
  switch (added) {
    case RepoAdded(repoId: final id):
      repoId = id;
    case RepoAddFailed(error: RepoError.duplicate):
      repoId =
          (await c
                  .read(pluginRepoRowsProvider)
                  .byUrl(canonicalRepoUrl(_repository)!))!
              .id;
    case RepoAddFailed(:final error):
      throw TestFailure(
        'repository $_repository refused ($error); is `python3 -m '
        'http.server 8765` running in the plugins clone?',
      );
  }
  try {
    final prepared = await services.held
        .prepareFromRepo(repoId, 'soundcloud')
        .result;
    final held = switch (prepared) {
      Ok(:final value) => value,
      Err(:final error) => throw TestFailure('SoundCloud not ready: $error'),
    };
    final installed = await c
        .read(pluginActionsProvider)
        .installer
        .install(held.token);
    if (installed is! Installed) {
      final why = switch (installed) {
        InstallRefused(:final failure) => 'refused: ${failure.name}',
        InstallPrepareFailed(:final failure) =>
          'prepare failed: ${failure.runtimeType}',
        _ => installed.runtimeType.toString(),
      };
      throw TestFailure('SoundCloud install ended as $why');
    }
    await _session(tester, h, held.installId);
    _summary(h);
  } finally {
    final removed = await services.repos.remove(repoId);
    if (removed == RepoRemoveResult.failed) {
      h.note('the test repository $_repository could not be removed');
    }
  }
}

Future<void> _session(WidgetTester tester, HlsHarness h, String install) async {
  final probe = PlayProbe(h);
  List<OnlineCard>? cards;
  for (final query in _queries) {
    final found = await searchCards(h, install, query);
    if (found.length < 2) continue;
    final opens = h.spy.opens.length;
    final clock = Stopwatch()..start();
    await playCard(h, probe, install, found, 0);
    if (await hlsOpenAt(h, opens)) {
      cards = found;
      h.note(
        '"$query": HLS track, tap -> sound ${clock.elapsedMilliseconds} ms',
      );
      break;
    }
    h.note('"$query": not an HLS track, next query');
  }
  if (cards == null) {
    h.skip('open', 'no SoundCloud query gave an HLS track');
    return;
  }
  h.note('open timing: ${h.timingTable()}');
  for (final line in h.logs.where(
    (l) =>
        l.contains('hls init boxes') ||
        l.contains('hls open') ||
        l.contains('hls uri raw-equal'),
  )) {
    h.note(line);
  }
  await probe.waitSound(null, const Duration(seconds: 20), '20 s of audio');
  final length = probe.lastPos?.duration;
  if (length != null && length > const Duration(seconds: 40)) {
    final seek = await probe.seekSettled(length * 0.7);
    h.note(
      'seek to 70 % of $length: time-pos ${seek.timePos} in ${seek.ms} ms',
    );
  }
  final first = probe.entry();
  await probe.controller.next();
  await probe.waitSound(first, const Duration(seconds: 3), 'next track');
  h.note('next: sounding; ${h.timingTable()}');

  // Gapless between two HLS tracks of the same results.
  await playCard(h, probe, install, cards, 0);
  await probe.waitLoaded();
  final span = Duration(
    milliseconds: (((await h.number('duration')) ?? 0) * 1000).round(),
  );
  if (span <= const Duration(seconds: 15)) {
    h.skip('hand-over', 'the track lasts only $span');
  } else {
    const tail = Duration(seconds: 3);
    await probe.controller.seek(span - tail);
    h.note(
      'hand-over: ${await probe.measureHandOver(duration: span.inMilliseconds / 1000)}',
    );
  }

  // The long mix: far seeks with their latency.
  final mixes = await searchCards(h, install, _mixQuery);
  if (mixes.isEmpty) {
    h.skip('far seeks', '"$_mixQuery" gave no results (search busy?)');
    return;
  }
  final at = mixes.indexWhere(
    (m) => (m.duration ?? Duration.zero) >= const Duration(minutes: 50),
  );
  if (at < 0) {
    h.skip('far seeks', 'no result of "$_mixQuery" lasts 50 minutes');
    return;
  }
  final mixOpen = h.spy.opens.length;
  await playCard(h, probe, install, mixes, at);
  if (!await hlsOpenAt(h, mixOpen)) {
    h.skip('far seeks', 'the mix opened as a progressive track, not HLS');
    return;
  }
  for (final target in [1800, 3000]) {
    final before = h.timings.length;
    final seek = await probe.seekSettled(Duration(seconds: target));
    await expectLanded(h, seek.timePos, target.toDouble(), late: 0.5);
    h.note(
      'mix seek to $target s: time-pos ${seek.timePos} in ${seek.ms} ms; '
      '${h.timings.skip(before).where((t) => t.contains('seek')).join(' | ')}',
    );
  }
  await probe.controller.pause();
}

/// Ends the live test: every step that could not run is listed, and the
/// test is marked skipped so the result never reads as a plain pass.
void _summary(HlsHarness h) {
  if (h.skipped.isEmpty) return;
  final list = h.skipped.join('; ');
  h.note('SKIPPED steps: $list');
  markTestSkipped('steps not run: $list');
}
