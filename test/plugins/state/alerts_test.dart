import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/tables.dart';
import 'package:hilody/src/plugins/state/config_form_provider.dart';
import 'package:hilody/src/plugins/data/install/sweep_and_restore.dart';
import 'package:hilody/src/plugins/data/store/plugin_row_types.dart';
import 'package:hilody/src/plugins/domain/install/install_id.dart';
import 'package:hilody/src/plugins/state/alerts_provider.dart';
import 'package:hilody/src/plugins/state/plugin_actions_provider.dart';
import 'package:hilody/src/plugins/state/plugin_page_provider.dart';
import 'package:hilody/src/plugins/state/plugin_store_providers.dart';
import 'package:hilody/src/plugins/domain/package/plugin_kind.dart';

import '../data/store_test_support.dart';
import '../domain/plugin_test_support.dart';
import 'state_test_support.dart';

const _url = 'https://repo.example.com/plugins.json';

void main() {
  late StateHarness h;
  tearDown(() => h.dispose());

  Future<String> install(
    String slug, {
    Map<String, Object?>? manifest,
    Map<String, Object> extra = const {},
  }) async {
    final id = repoInstallId(_url, slug);
    await h.started();
    await h.container
        .read(pluginRowsProvider)
        .installOrRevive(
          id,
          draftOf(packageOf(manifest, extra), 'v3-1'),
          PluginSource.repo(_url, slug),
        );
    return id;
  }

  Future<PluginAlerts> alerts() async =>
      (await h.settled(pluginAlertsProvider)).requireValue;

  test('a plugin with nothing wrong has no alert', () async {
    h = StateHarness();
    await install('a');
    final a = await alerts();
    expect(a.any, isFalse);
    expect(a.of('x'), isEmpty);
  });

  test('a required setting without a value, until it is set', () async {
    h = StateHarness();
    final id = await install(
      'a',
      manifest: withConfig({
        'token': {
          'title': 'Token',
          'mode': 'input',
          'format': 'text',
          'required': true,
        },
      }),
    );
    expect((await alerts()).of(id), {PluginAlert.missingRequiredConfig});

    await h.container
        .read(pluginActionsProvider)
        .configWrites
        .setValue(id, 'token', 'abc');
    expect((await alerts()).any, isFalse);
  });

  test('the configs are read at once, not one query per plugin', () async {
    h = StateHarness();
    final a = await install('a');
    final b = await install('b');
    await alerts();
    // ignore: deprecated_member_use -- riverpod 3.5 has no `.exist` yet
    expect(h.container.exists(pluginConfigProvider(a)), isFalse);
    // ignore: deprecated_member_use -- riverpod 3.5 has no `.exist` yet
    expect(h.container.exists(pluginConfigProvider(b)), isFalse);
  });

  test('a choice the plugin lists itself is not the user\'s', () async {
    h = StateHarness();
    final id = await install(
      'a',
      manifest: withConfig({
        'model': {
          'title': 'Model',
          'mode': 'select',
          'custom': true,
          'options': [
            {'value': 'fast', 'title': 'Fast'},
          ],
        },
      }),
    );
    await h.db.customStatement(
      'INSERT OR REPLACE INTO plugin_data '
      '(install_id, config_json, custom_choices_json) '
      "VALUES ('$id', '{}', "
      '\'{"model":[{"value":"fast"},{"value":"mine"}]}\')',
    );

    final form = (await h.settled(configFormProvider(id))).requireValue!;

    expect(form.isOwn('model', 'fast'), isFalse);
    expect(form.isOwn('model', 'mine'), isTrue);
  });

  test('missing folders: download or pick the file', () async {
    h = StateHarness();
    final a = await install('a');
    final b = await install('b');
    final row = (await h.container.read(pluginRowsProvider).liveById(a))!;
    h.container.read(pluginActionsProvider).activity.setMissing([
      RestoreCandidate(row, RestoreAction.download),
      RestoreCandidate(
        (await h.container.read(pluginRowsProvider).liveById(b))!,
        RestoreAction.pickFile,
      ),
    ]);

    final result = await alerts();

    expect(result.of(a), {PluginAlert.packageMissing});
    expect(result.of(b), {PluginAlert.reinstallFromFile});
    expect(result.any, isTrue);
  });

  test('a stored manifest that no longer reads is broken', () async {
    h = StateHarness();
    final id = await install('a');
    await h.db.customStatement("UPDATE plugins SET manifest_json = '{'");
    expect((await alerts()).of(id), {PluginAlert.broken});
  });

  Future<List<String>> installStreams(int n) async => [
    for (var i = 0; i < n; i++)
      await install(
        'p$i',
        manifest: streamingManifest(),
        extra: {'src/stream.js': 'x'},
      ),
  ];

  test('a third streaming plugin needs Pro, not with it', () async {
    for (final unlocked in [false, true]) {
      h = StateHarness(unlocked: unlocked);
      final ids = await installStreams(3);
      final result = await alerts();
      expect(result.of(ids[0]), isEmpty);
      expect(result.of(ids[1]), isEmpty);
      expect(result.of(ids[2]), unlocked ? isEmpty : {PluginAlert.proRequired});
      await h.dispose();
    }
    h = StateHarness();
  });

  test(
    'the two last-used streaming plugins keep the slots without Pro',
    () async {
      h = StateHarness();
      final ids = await installStreams(3);
      await h.settings.write('plugins.streamingSlot', [ids[2], ids[1]]);
      final result = await alerts();
      expect(result.of(ids[0]), {PluginAlert.proRequired});
      expect(result.of(ids[1]), isEmpty);
      expect(result.of(ids[2]), isEmpty);
    },
  );

  test('the older single-id preference still reads', () async {
    h = StateHarness();
    final ids = await installStreams(3);
    await h.settings.write('plugins.streamingSlot', ids[2]);
    final result = await alerts();
    expect(result.of(ids[0]), isEmpty);
    expect(result.of(ids[1]), {PluginAlert.proRequired});
    expect(result.of(ids[2]), isEmpty);
  });

  test('a bad stored preference reads as none: the oldest hold', () async {
    for (final bad in <Object>[
      1,
      [1],
      ['x', null],
    ]) {
      h = StateHarness();
      final ids = await installStreams(3);
      await h.settings.write('plugins.streamingSlot', bad);
      final result = await alerts();
      expect(result.of(ids[0]), isEmpty, reason: '$bad');
      expect(result.of(ids[1]), isEmpty, reason: '$bad');
      expect(result.of(ids[2]), {PluginAlert.proRequired}, reason: '$bad');
      await h.dispose();
    }
    h = StateHarness();
  });

  test(
    'the oldest streaming plugin is offline: working ones keep the slots',
    () async {
      h = StateHarness();
      final ids = await installStreams(3);
      final row = (await h.container
          .read(pluginRowsProvider)
          .liveById(ids[0]))!;
      h.container.read(pluginActionsProvider).activity.setMissing([
        RestoreCandidate(row, RestoreAction.download),
      ]);

      final result = await alerts();

      // The two others work, so the oldest one is the one that waits.
      expect(result.of(ids[1]), isEmpty);
      expect(result.of(ids[2]), isEmpty);
      expect(result.of(ids[0]), {
        PluginAlert.packageMissing,
        PluginAlert.proRequired,
      });
    },
  );

  test('the page of a plugin: row, manifest, alerts, state', () async {
    h = StateHarness();
    final id = await install('a');
    h.container.read(pluginActionsProvider).activity.flagReview(id);

    final page = (await h.settled(pluginPageProvider(id))).requireValue!;

    expect(page.row.installId, id);
    expect(page.manifest?.kind, PluginKind.lyrics);
    expect(page.waitingReview, isTrue);
    expect(page.updating, isFalse);
    expect(page.missing, isNull);
    expect((await h.settled(pluginPageProvider('plugin-none'))).value, isNull);
  });

  test(
    'the page names the missing setting and what an address field holds',
    () async {
      h = StateHarness();
      final id = await install(
        'a',
        manifest: withConfig({
          'token': {
            'title': 'Token',
            'mode': 'input',
            'format': 'text',
            'required': true,
          },
          'server': {'title': 'Server', 'mode': 'input', 'format': 'url'},
        }),
      );

      var page = (await h.settled(pluginPageProvider(id))).requireValue!;
      expect(page.missingConfig, ['Token']);
      expect(page.endpoints.single.label, 'Server');
      expect(page.endpoints.single.hosts, isEmpty);
      expect(page.update, isNull);

      final writes = h.container.read(pluginActionsProvider).configWrites;
      await writes.setValue(id, 'token', 'abc');
      await writes.setValue(id, 'server', 'https://lyrics.home.lan:8443/api');
      page = (await h.settled(pluginPageProvider(id))).requireValue!;
      expect(page.missingConfig, isEmpty);
      expect(page.endpoints.single.hosts, ['lyrics.home.lan']);
    },
  );

  test('installed by kind carries the restore state', () async {
    h = StateHarness();
    final id = await install('a');
    final row = (await h.container.read(pluginRowsProvider).liveById(id))!;
    h.container.read(pluginActionsProvider).activity.setMissing([
      RestoreCandidate(row, RestoreAction.download),
    ]);

    final grouped = (await h.settled(installedByKindProvider)).requireValue;

    expect(
      grouped.of(PluginKind.lyrics).single.missing,
      RestoreAction.download,
    );
    expect(grouped.of(PluginKind.streaming), isEmpty);
  });

  test('a database error is the error state', () async {
    h = StateHarness(
      more: [
        installedPluginsProvider.overrideWith(
          (ref) => Stream<List<PluginRow>>.error(StateError('db gone')),
        ),
      ],
    );
    expect((await h.settled(pluginAlertsProvider)).hasError, isTrue);
    expect((await h.settled(pluginPageProvider('x'))).hasError, isTrue);
  });
}
