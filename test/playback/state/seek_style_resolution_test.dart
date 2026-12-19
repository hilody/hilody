import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/tables.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/plugins/data/install/plugin_activity.dart';
import 'package:hilody/src/plugins/data/install/sweep_and_restore.dart';
import 'package:hilody/src/plugins/data/store/plugin_row_types.dart';
import 'package:hilody/src/plugins/domain/install/install_id.dart';
import 'package:hilody/src/plugins/domain/package/package_reader.dart';
import 'package:hilody/src/plugins/state/plugin_actions_provider.dart';
import 'package:hilody/src/plugins/state/plugin_store_providers.dart';
import 'package:hilody/src/playback/domain/plugin_seek_style.dart';
import 'package:hilody/src/playback/domain/seek_bar_style.dart';
import 'package:hilody/src/playback/domain/seek_style_choice.dart';
import 'package:hilody/src/plugins/domain/package/seekbar_spec.dart';
import 'package:hilody/src/playback/domain/seek_style_resolver.dart';
import 'package:hilody/src/playback/state/installed_seek_styles_provider.dart';

import '../../plugins/data/store_test_support.dart';
import '../../plugins/state/state_test_support.dart';
import '../../support/async_settle.dart';

const _zips = 'test/plugins/fixtures/seekbar/zips';
const _url = 'https://repo.example.com/plugins.json';

class _CountingInstalledSeekStyles extends InstalledSeekStylesNotifier {
  int builds = 0;

  @override
  AsyncValue<InstalledSeekStyles> build() {
    builds++;
    return super.build();
  }
}

void main() {
  late StateHarness h;
  tearDown(() => h.dispose());

  Future<String> install(String slug, {bool breakManifest = false}) async {
    final bytes = File('$_zips/$slug.zip').readAsBytesSync();
    final package = switch (readPackage(bytes)) {
      Ok(:final value) => value,
      Err(:final error) => fail('refused: $error'),
    };
    final id = repoInstallId(_url, slug);
    await h.started();
    await h.container
        .read(pluginRowsProvider)
        .installOrRevive(
          id,
          PluginDraft.fromPackage(package, packageDir: 'v1-1'),
          PluginSource.repo(_url, slug),
        );
    if (breakManifest) {
      await h.db.customStatement(
        "UPDATE plugins SET manifest_json = 'not json' WHERE install_id = ?",
        [id],
      );
    }
    return id;
  }

  Future<void> choose(String id, {String? star}) async {
    await h.settings.write('playback.seek_bar_style', 'plugin:$id');
    if (star != null) {
      await h.settings.write('playback.seek_bar_fallback', 'plugin:$star');
    }
  }

  Future<InstalledSeekStyles> styles() async =>
      (await h.settled(installedSeekStylesProvider)).requireValue;

  test('lists seek bar plugins sorted, with their spec', () async {
    h = StateHarness();
    final neon = await install('neon');
    final runner = await install('runner');
    final all = await styles();
    expect(all.list.map((s) => s.installId), [neon, runner]);
    expect(all.byId[neon]!.name, 'Neon');
    expect(all.byId[neon]!.base, SeekBarStyle.bars);
    expect(all.byId[neon]!.isReadable, isTrue);
    expect(all.byId[runner]!.base, SeekBarStyle.flat);
    expect(all.byId[runner]!.canBeFallback, isTrue);
  });

  test('a manifest that no longer reads is unreadable, row kept', () async {
    h = StateHarness();
    final id = await install('neon', breakManifest: true);
    final style = (await styles()).byId[id]!;
    expect(style.unreadable, UnreadableReason.broken);
    expect(style.spec, isNull);
    expect(style.isReadable, isFalse);
  });

  test('a missing package folder uses the app alerts', () async {
    h = StateHarness();
    final a = await install('neon');
    final b = await install('runner');
    final rows = h.container.read(pluginRowsProvider);
    h.container.read(pluginActionsProvider).activity.setMissing([
      RestoreCandidate((await rows.liveById(a))!, RestoreAction.download),
      RestoreCandidate((await rows.liveById(b))!, RestoreAction.pickFile),
    ]);
    final all = await styles();
    expect(all.byId[a]!.unreadable, UnreadableReason.packageMissing);
    expect(all.byId[b]!.unreadable, UnreadableReason.reinstallFromFile);
    expect(all.byId[a]!.spec, isNotNull, reason: 'the name and spec stay');
  });

  test('other plugin kinds are not listed', () async {
    h = StateHarness();
    await install('neon');
    await h.container
        .read(pluginRowsProvider)
        .installOrRevive(
          testInstallId(5),
          draftOf(packageOf(), 'v1-1'),
          PluginSource.repo(_url, 'lyrics'),
        );
    expect((await styles()).list, hasLength(1));
  });

  group('resolved style', () {
    test('while loading a stored plugin is pending, built-in is not', () async {
      h = StateHarness();
      final id = await install('neon');
      await choose(id, star: id);
      // Nothing has settled yet: the plugin streams have not emitted.
      final first = h.container.read(resolvedSeekStyleProvider);
      expect(first.shownMain, isNull);
      expect(first.shownFallback, isNull);
      expect(first.mainPending && first.fallbackPending, isTrue);
      expect(first.unreadableMain, isNull);
      expect(first.main.wire, 'plugin:$id', reason: 'the choice is kept');

      await h.settings.write('playback.seek_bar_style', 'dots');
      final builtin = h.container.read(resolvedSeekStyleProvider);
      expect(builtin.shownMain, const DrawnBuiltin(SeekBarStyle.dots));
      expect(builtin.mainPending, isFalse);
    });

    test('loading then loaded healthy: the plugin is drawn', () async {
      h = StateHarness();
      final id = await install('neon');
      await choose(id);
      final seen = <ResolvedSeekStyles>[];
      h.container.listen(
        resolvedSeekStyleProvider,
        (_, next) => seen.add(next),
        fireImmediately: true,
      );
      await h.settled(resolvedSeekStyleProvider);
      expect(seen.first.shownMain, isNull);
      expect(
        seen.every(
          (r) =>
              r.shownMain != const DrawnBuiltin(SeekBarStyle.bars) ||
              r.shownMain == null,
        ),
        isTrue,
        reason: 'never a Vạch frame while loading',
      );
      final last = seen.last;
      expect(last.shownMain, isA<DrawnPlugin>());
      expect((last.shownMain! as DrawnPlugin).plugin.installId, id);
    });

    test(
      'loading then loaded broken: Vạch and the unreadable plugin',
      () async {
        h = StateHarness();
        final id = await install('neon', breakManifest: true);
        await choose(id);
        final seen = <ResolvedSeekStyles>[];
        h.container.listen(
          resolvedSeekStyleProvider,
          (_, next) => seen.add(next),
          fireImmediately: true,
        );
        await h.settled(resolvedSeekStyleProvider);
        expect(seen.first.shownMain, isNull);
        final last = seen.last;
        expect(last.shownMain, const DrawnBuiltin(SeekBarStyle.bars));
        expect(last.unreadableMain?.installId, id);
        expect(last.main.wire, 'plugin:$id', reason: 'the stored value stays');
      },
    );

    test('a removed plugin: Vạch, not unreadable, value kept', () async {
      h = StateHarness();
      final id = await install('neon');
      await choose(id);
      await h.container.read(pluginRowsProvider).remove(id);
      final r = await h.settled(resolvedSeekStyleProvider);
      expect(r.shownMain, const DrawnBuiltin(SeekBarStyle.bars));
      expect(r.unreadableMain, isNull);
      expect(h.settings.read('playback.seek_bar_style'), 'plugin:$id');
    });

    test('unknown stored style resolves to Bars and keeps raw value', () async {
      h = StateHarness();
      await h.settings.write('playback.seek_bar_style', 'sparkle');
      final r = h.container.read(resolvedSeekStyleProvider);
      expect(r.shownMain, const DrawnBuiltin(SeekBarStyle.bars));
      expect(r.main, const BuiltinSeekStyle(SeekBarStyle.bars));
      expect(r.unreadableMain, isNull);
      expect(h.settings.read('playback.seek_bar_style'), 'sparkle');
    });

    test('notifies only when something drawn changes', () async {
      h = StateHarness();
      final id = await install('neon');
      await choose(id);
      await h.settled(resolvedSeekStyleProvider);
      var notified = 0;
      h.container.listen(resolvedSeekStyleProvider, (_, _) => notified++);
      // Another seek bar plugin appears: the list changes, the result not.
      await install('runner');
      for (var i = 0; i < 10; i++) {
        await Future<void>.delayed(Duration.zero);
      }
      expect(notified, 0);
      expect(
        (await styles()).list,
        hasLength(2),
        reason: 'the list did change',
      );
    });
  });

  group('stored manifest', () {
    Future<void> rewrite(
      String id,
      void Function(Map<String, Object?> json) edit,
    ) async {
      final row = (await h.container.read(pluginRowsProvider).liveById(id))!;
      final json = jsonDecode(row.manifestJson) as Map<String, Object?>;
      edit(json);
      await h.db.customStatement(
        'UPDATE plugins SET manifest_json = ? WHERE install_id = ?',
        [jsonEncode(json), id],
      );
    }

    test(
      'strict-invalid but lenient-valid stays readable, with defaults',
      () async {
        h = StateHarness();
        final id = await install('runner');
        await rewrite(id, (json) {
          final seekbar = json['seekbar']! as Map<String, Object?>;
          seekbar['track'] = {'kind': 'flat', 'stroke': 'wavy'};
          seekbar['baseline'] = 5;
          seekbar['glow'] = 99;
        });
        final style = (await styles()).byId[id]!;
        expect(style.unreadable, isNull);
        expect(style.isReadable, isTrue);
        final track = style.spec!.track as FlatTrack;
        expect(track.stroke, TrackStroke.solid);
        expect(style.spec!.baseline, 0.9, reason: 'clamped');
        expect(style.spec!.glow, 16);
      },
    );

    test(
      'a block that cannot be read at all draws as the default flat',
      () async {
        h = StateHarness();
        final id = await install('runner');
        await rewrite(id, (json) => json['seekbar'] = 'nonsense');
        final style = (await styles()).byId[id]!;
        expect(style.isReadable, isTrue);
        expect(style.spec!.track, isA<FlatTrack>());
      },
    );

    test('a manifest that is broken beyond the block is unreadable', () async {
      h = StateHarness();
      final id = await install('runner');
      await rewrite(id, (json) => (json['metadata']! as Map)['name'] = '');
      expect((await styles()).byId[id]!.unreadable, UnreadableReason.broken);
    });
  });

  group('transitions', () {
    test(
      'a plugin that breaks while loaded becomes Vạch plus unreadable',
      () async {
        h = StateHarness();
        final id = await install('neon');
        await choose(id);
        final healthy = await h.settled(resolvedSeekStyleProvider);
        expect(healthy.shownMain, isA<DrawnPlugin>());
        final row = (await h.container.read(pluginRowsProvider).liveById(id))!;
        h.container.read(pluginActionsProvider).activity.setMissing([
          RestoreCandidate(row, RestoreAction.download),
        ]);
        for (var i = 0; i < 10; i++) {
          await Future<void>.delayed(Duration.zero);
        }
        final broken = h.container.read(resolvedSeekStyleProvider);
        expect(broken.shownMain, const DrawnBuiltin(SeekBarStyle.bars));
        expect(broken.unreadableMain?.installId, id);
        expect(
          broken.unreadableMain?.unreadable,
          UnreadableReason.packageMissing,
        );
        expect(broken.main.wire, 'plugin:$id');
      },
    );

    test('installing another plugin never goes back to pending', () async {
      h = StateHarness();
      final id = await install('neon');
      await choose(id);
      await h.settled(resolvedSeekStyleProvider);
      final seen = <bool>[];
      h.container.listen(
        installedSeekStylesProvider,
        (_, next) => seen.add(next.hasValue),
      );
      await install('runner');
      for (var i = 0; i < 10; i++) {
        await Future<void>.delayed(Duration.zero);
      }
      expect(seen, isNotEmpty, reason: 'the list did change');
      expect(seen, everyElement(isTrue), reason: 'never loading again');
      expect(h.container.read(resolvedSeekStyleProvider).mainPending, isFalse);
    });

    test('a plugin list that cannot be read: Vạch, not unreadable', () async {
      h = StateHarness(
        more: [
          installedPluginsProvider.overrideWith(
            (ref) => Stream<List<PluginRow>>.error(StateError('db')),
          ),
        ],
      );
      final id = repoInstallId(_url, 'neon');
      await choose(id);
      final r = await h.settled(resolvedSeekStyleProvider);
      expect(r.shownMain, const DrawnBuiltin(SeekBarStyle.bars));
      expect(r.unreadableMain, isNull);
      expect(r.main.wire, 'plugin:$id');
      expect(h.container.read(installedSeekStylesProvider).hasError, isTrue);
    });
  });

  group('startup activity wait', () {
    test(
      'waits for first activity snapshot when a seek bar plugin is installed '
      'and reports packageMissing without a readable step in between',
      () async {
        final activity = StreamController<PluginActivitySnapshot>.broadcast();
        addTearDown(activity.close);
        h = StateHarness(
          more: [pluginActivityProvider.overrideWith((ref) => activity.stream)],
        );
        final id = await install('neon');
        await choose(id);

        final seenStyles = <AsyncValue<InstalledSeekStyles>>[];
        final seenResolved = <ResolvedSeekStyles>[];
        final stylesSub = h.container.listen(
          installedSeekStylesProvider,
          (_, next) => seenStyles.add(next),
          fireImmediately: true,
        );
        final resolvedSub = h.container.listen(
          resolvedSeekStyleProvider,
          (_, next) => seenResolved.add(next),
          fireImmediately: true,
        );
        h.addListener(stylesSub);
        h.addListener(resolvedSub);
        await until(
          () =>
              h.container.read(installedPluginsProvider).hasValue &&
              activity.hasListener,
          timeout: const Duration(seconds: 2),
          what: 'installed plugins to load and activity stream to have a listener',
        );
        expect(
          h.container.read(installedSeekStylesProvider).isLoading,
          isTrue,
          reason: 'pending while activity has not emitted yet',
        );
        expect(h.container.read(resolvedSeekStyleProvider).mainPending, isTrue);
        expect(
          seenStyles.every((s) => s.isLoading),
          isTrue,
          reason: 'no readable emission before activity settles',
        );

        activity.add(
          PluginActivitySnapshot(missing: {id: RestoreAction.download}),
        );
        await until(
          () => h.container.read(installedSeekStylesProvider).hasValue,
          timeout: const Duration(seconds: 2),
          what: 'installedSeekStylesProvider to settle after initial activity snapshot',
        );

        final settled = h.container.read(installedSeekStylesProvider);
        expect(settled.hasValue, isTrue);
        expect(
          settled.requireValue.byId[id]!.unreadable,
          UnreadableReason.packageMissing,
        );
        expect(
          seenStyles
              .where((s) => s.hasValue)
              .every((s) => !s.requireValue.byId[id]!.isReadable),
          isTrue,
          reason: 'never marked readable before packageMissing',
        );
        expect(
          seenResolved.every((r) => r.shownMain is! DrawnPlugin),
          isTrue,
          reason: 'never drawn as a readable plugin before packageMissing',
        );
      },
    );

    test(
      'does not wait for activity when no seek bar plugin is installed',
      () async {
        final activity = StreamController<PluginActivitySnapshot>.broadcast();
        addTearDown(activity.close);
        h = StateHarness(
          more: [pluginActivityProvider.overrideWith((ref) => activity.stream)],
        );
        await h.started();
        // Non-seekbar plugin still should not cause a wait.
        await h.container
            .read(pluginRowsProvider)
            .installOrRevive(
              testInstallId(9),
              draftOf(packageOf(), 'v1-1'),
              PluginSource.repo(_url, 'lyrics'),
            );

        final settled = await h.settled(installedSeekStylesProvider);
        expect(settled.hasValue, isTrue);
        expect(settled.requireValue.list, isEmpty);
      },
    );

    test('does not hang in pending when activity stream errors', () async {
      h = StateHarness(
        more: [
          pluginActivityProvider.overrideWith(
            (ref) => Stream<PluginActivitySnapshot>.error(StateError('scan')),
          ),
        ],
      );
      final id = await install('neon');
      await choose(id);

      final settled = await h.settled(installedSeekStylesProvider);
      expect(settled.hasValue, isTrue);
      expect(settled.requireValue.byId[id]!.isReadable, isTrue);
      expect(h.container.read(resolvedSeekStyleProvider).mainPending, isFalse);
    });

    test('does not rebuild on activity progress ticks after initial snapshot', () async {
      final activity = StreamController<PluginActivitySnapshot>.broadcast();
      addTearDown(activity.close);
      final counter = _CountingInstalledSeekStyles();
      h = StateHarness(
        more: [
          pluginActivityProvider.overrideWith((ref) => activity.stream),
          installedSeekStylesProvider.overrideWith(() => counter),
        ],
      );
      final id = await install('neon');
      h.addListener(h.container.listen(installedSeekStylesProvider, (_, _) {}));
      await until(
        () =>
            h.container.read(installedPluginsProvider).hasValue &&
            activity.hasListener,
        timeout: const Duration(seconds: 2),
        what:
            'installed plugins to load and activity stream to have a listener',
      );
      activity.add(const PluginActivitySnapshot());
      await until(
        () => h.container.read(installedSeekStylesProvider).hasValue,
        timeout: const Duration(seconds: 2),
        what: 'installedSeekStylesProvider to settle after initial activity snapshot',
      );
      expect(h.container.read(installedSeekStylesProvider).hasValue, isTrue);
      final buildsAfterSettle = counter.builds;

      // Emit several progress updates (updating ids and update-all ticks).
      activity.add(PluginActivitySnapshot(updating: {id}));
      activity.add(
        PluginActivitySnapshot(
          updating: {id},
          updateAll: const UpdateAllState(running: true, done: 1, total: 3),
        ),
      );
      activity.add(
        const PluginActivitySnapshot(
          updateAll: UpdateAllState(running: true, done: 2, total: 3),
        ),
      );
      const lastSnapshot = PluginActivitySnapshot(
        updateAll: UpdateAllState(running: false, done: 3, total: 3),
      );
      activity.add(lastSnapshot);
      await until(
        () => identical(
          h.container.read(pluginActivityProvider).value,
          lastSnapshot,
        ),
        timeout: const Duration(seconds: 2),
        what: 'last progress snapshot to reach pluginActivityProvider',
      );
      await pumpEventQueue();
      expect(
        h.container.read(pluginActivityProvider).value,
        same(lastSnapshot),
      );

      expect(
        counter.builds,
        buildsAfterSettle,
        reason: 'progress ticks must not rebuild installedSeekStylesProvider',
      );
    });
  });
}
