import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/foundation/result.dart';
import 'package:kanaru/src/plugins/data/install/sweep_and_restore.dart';
import 'package:kanaru/src/plugins/data/store/plugin_row_types.dart';
import 'package:kanaru/src/plugins/domain/install/install_id.dart';
import 'package:kanaru/src/plugins/domain/package/package_reader.dart';
import 'package:kanaru/src/plugins/state/plugin_actions_provider.dart';
import 'package:kanaru/src/plugins/state/plugin_store_providers.dart';
import 'package:kanaru/src/playback/domain/plugin_seek_style.dart';
import 'package:kanaru/src/playback/domain/seek_bar_style.dart';
import 'package:kanaru/src/playback/domain/seek_style_resolver.dart';
import 'package:kanaru/src/playback/state/installed_seek_styles_provider.dart';

import '../../plugins/data/store_test_support.dart';
import '../../plugins/state/state_test_support.dart';

const _zips = 'test/plugins/fixtures/seekbar/zips';
const _url = 'https://repo.example.com/plugins.json';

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
      expect(first.pending, isTrue);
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
}
