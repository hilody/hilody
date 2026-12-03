import 'dart:io';

import 'package:flutter/widgets.dart' show Size;
import 'package:flutter_test/flutter_test.dart';
import 'package:logging/logging.dart';

import 'package:kanaru/src/plugins/domain/install/repo_results.dart';
import 'package:kanaru/src/plugins/state/install_ops.dart';
import 'package:kanaru/src/plugins/state/plugin_services_provider.dart';

import 'online_hls_harness.dart';
import 'online_hls_live_steps.dart';
import 'online_hls_probe.dart';
import 'online_sources_install.dart';
import 'online_sources_local.dart';
import 'online_sources_logs.dart';
import 'online_sources_plan.dart';
import 'online_sources_steps.dart';

/// Every streaming plugin of the served plugins clone (except the ones in
/// [notRunReasons]) on the real network, one app session, then a local file
/// check. All sources run before the test fails on any failure.
Future<void> sourcesLive(WidgetTester tester) async {
  if (Platform.isLinux) {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1400, 900);
    addTearDown(tester.view.reset);
  }
  final h = await HlsHarness.start(tester);
  final logs = ProxyLogs();
  final sub = Logger.root.onRecord.listen(logs.add);
  final restoreOrder = await pinPlayOrder(h);
  final probe = PlayProbe(h);
  final results = <SourceResult>[];
  ({int id, bool added})? repo;
  final installedNow = <String, String>{};
  final cleanup = <String>[];
  try {
    try {
      results.add(await runLocalCheck(h, probe));
    } on Object catch (e) {
      results.add(
        SourceResult('local')..failures.add('run: unexpected ${e.runtimeType}'),
      );
    }
    final served = await servedStreamingSlugs();
    if (served.isEmpty) {
      results.add(
        SourceResult('served')..failures.add('setup: no streaming plugin'),
      );
    }
    repo = await ensureRepo(h);
    final slugs = {
      ...served,
      ...sourceSpecs.keys,
      ...notRunReasons.keys,
    }.toList()..sort();
    for (final slug in slugs) {
      final r = SourceResult(slug);
      results.add(r);
      logs.reset();
      await _one(h, probe, repo.id, slug, served, r, logs, installedNow);
      say(r.line, token: h.token);
    }
  } finally {
    await sub.cancel();
    try {
      await restoreOrder();
    } on Object catch (e) {
      cleanup.add('restore play order: ${e.runtimeType}');
    }
    // Only what this run installed goes again; reused plugins stay.
    for (final e in installedNow.entries) {
      try {
        final res = await h.c.read(installOpsProvider).remove(e.value);
        say('removed ${e.key} ($res)');
      } on Object catch (err) {
        say('remove ${e.key} failed: ${err.runtimeType}');
        cleanup.add('remove ${e.key}: ${err.runtimeType}');
      }
    }
    if (repo != null && repo.added) {
      try {
        final gone = await h.c
            .read(pluginServicesProvider)
            .repos
            .remove(repo.id);
        if (gone == RepoRemoveResult.failed) cleanup.add('remove repo failed');
      } on Object catch (e) {
        cleanup.add('remove repo: ${e.runtimeType}');
      }
    }
    for (final c in cleanup) {
      say('CLEANUP FAILED: $c');
    }
    say('--- table ---');
    for (final r in results) {
      say(r.line, token: h.token);
    }
  }
  final failed = results.where((r) => r.failed).map((r) => r.slug).toList();
  expect(failed, isEmpty, reason: 'sources failed: $failed');
  expect(cleanup, isEmpty, reason: 'the device was left dirty: $cleanup');
}

Future<void> _one(
  HlsHarness h,
  PlayProbe probe,
  int repoId,
  String slug,
  Set<String> served,
  SourceResult r,
  ProxyLogs logs,
  Map<String, String> installedNow,
) async {
  final why = notRunReasons[slug];
  if (why != null) {
    r.notRun = why;
    return;
  }
  // Anything else that is missing is a failure, never a NOT RUN.
  final spec = sourceSpecs[slug];
  if (spec == null) {
    r.failures.add('setup: served streaming plugin has no spec');
    return;
  }
  if (!served.contains(slug)) {
    r.failures.add('setup: not in the served repository');
    return;
  }
  try {
    final inst = await ensureInstalled(h, repoId, slug, spec);
    r.install = inst.failure ?? inst.how;
    final id = inst.id;
    if (id != null && inst.how == 'installed') installedNow[slug] = id;
    if (id == null) {
      r.failures.add('install: ${inst.failure}');
      return;
    }
    await runOnlineSource(h, probe, id, spec, r);
  } on Object catch (e) {
    say('${r.slug}: unexpected ${e.runtimeType}: $e', token: h.token);
    r.failures.add('run: unexpected ${e.runtimeType}');
  }
  r.proxyWarn = logs.warn;
  for (final l in logs.lines) {
    say('${r.slug}: proxy $l', token: h.token);
  }
  if (logs.severe > 0) {
    r.failures.add('proxy: ${logs.severe} SEVERE: ${logs.firstSevere}');
  }
}
