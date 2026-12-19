import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/widgets.dart' show Align, Color, SizedBox;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/hilody.dart';
import 'package:hilody/hilody_bootstrap.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/fonts/data/font_registrar.dart';
import 'package:hilody/src/library/state/cloud/cloud_play_touch.dart';
import 'package:hilody/src/platform/domain/network_cost.dart';
import 'package:hilody/src/platform/state/network_cost_provider.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/playback/domain/now_playing.dart';
import 'package:hilody/src/playback/domain/playback_views.dart';
import 'package:hilody/src/playback/domain/plugin_seek_style.dart';
import 'package:hilody/src/playback/domain/seek_bar_style.dart';
import 'package:hilody/src/playback/domain/seek_skin_random.dart';
import 'package:hilody/src/playback/domain/seek_style_choice.dart';
import 'package:hilody/src/playback/domain/seek_style_resolver.dart';
import 'package:hilody/src/playback/state/installed_seek_styles_provider.dart';
import 'package:hilody/src/playback/state/installed_skin_seek_styles_provider.dart';
import 'package:hilody/src/playback/state/playback_position_provider.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/playback/state/player_ready.dart';
import 'package:hilody/src/playback/state/seek_bar_style_provider.dart';
import 'package:hilody/src/playback/state/seek_skin_providers.dart';
import 'package:hilody/src/playback/state/seek_skin_random_provider.dart';
import 'package:hilody/src/playback/ui/play_mark_for.dart';
import 'package:hilody/src/playback/ui/playback_waveform_seek_bar.dart';
import 'package:hilody/src/plugins/data/skins/skin_files.dart';
import 'package:hilody/src/plugins/data/skins/skin_rows.dart';
import 'package:hilody/src/plugins/data/skins/skin_update_candidates.dart';
import 'package:hilody/src/plugins/domain/package/package_limits.dart';
import 'package:hilody/src/plugins/domain/package/seekbar_spec.dart';
import 'package:hilody/src/plugins/domain/package/skin_warning.dart';
import 'package:hilody/src/plugins/domain/skins/skin_install_rules.dart';
import 'package:hilody/src/plugins/domain/skins/skin_manifest.dart';
import 'package:hilody/src/plugins/domain/skins/skin_package.dart';
import 'package:hilody/src/plugins/domain/skins/skin_store_models.dart';
import 'package:hilody/src/plugins/state/skins/skin_ops.dart';
import 'package:hilody/src/plugins/state/skins/skin_services_provider.dart';
import 'package:hilody/src/plugins/state/skins/skin_store_providers.dart';
import 'package:hilody/src/plugins/state/skins/skin_views_provider.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart' show MaterialApp, Scaffold;

import '../../../database/support/test_db.dart';
import '../../../playback/support/fake_skin_codec.dart';
import '../../fixtures/image_bytes.dart';
import '../../../support/async_settle.dart';
import '../../../support/memory_settings_store.dart';
import '../../../support/test_app_paths.dart';

String _skinId(int n) => 'skin-${n.toRadixString(16).padLeft(32, '0')}';

SkinManifest _manifest({
  String id = 'neon',
  String name = 'Neon',
  int version = 1,
  String? previewLight = 'seekbar-light.png',
  String? previewDark = 'preview/seekbar-dark.png',
}) => SkinManifest(
  schema: 1,
  id: id,
  version: version,
  name: name,
  author: 'hilody',
  license: 'CC0-1.0',
  description: 'Glowing bars.',
  seekbarPreview: SkinPreviewPaths(light: previewLight, dark: previewDark),
  seekbar: const SeekbarSpec(
    track: FlatTrack(),
    thumb: SpriteThumb(
      image: 'assets/t.png',
      width: 16,
      height: 16,
      anchorX: 0.5,
      anchorY: 0.5,
    ),
  ),
);

String _manifestJson({required String id, required String name}) => jsonEncode({
  'schema': 1,
  'id': id,
  'version': 1,
  'name': name,
  'author': 'hilody',
  'license': 'CC0-1.0',
  'description': 'Skin $name',
  'preview': {
    'seekbar': {'light': 'seekbar-light.png', 'dark': 'seekbar-dark.png'},
  },
  'seekbar': {
    'track': {'kind': 'flat'},
  },
});

InstalledSkinView _view(
  String installId, {
  String id = 'neon',
  String name = 'Neon',
  int version = 1,
  String? packageDir = 'v1-100',
  String? packageSha256,
  int updatedAt = 100,
  List<String> parts = const ['seekbar'],
  SkinUnreadableReason? unreadableReason,
  SkinManifest? manifest,
}) => InstalledSkinView(
  installId: installId,
  id: id,
  version: version,
  parts: parts,
  name: name,
  author: 'hilody',
  description: 'Glowing bars.',
  license: 'CC0-1.0',
  size: 1024,
  origin: SkinOrigin.repo,
  repoUrl: 'https://skins.example/skins.json',
  packageDir: packageDir,
  packageSha256: packageSha256 ?? 'a' * 64,
  installedAt: 100,
  updatedAt: updatedAt,
  manifest: unreadableReason == SkinUnreadableReason.broken
      ? null
      : (manifest ?? _manifest(id: id, name: name, version: version)),
  unreadableReason: unreadableReason,
);

class _FakeNetworkCost implements NetworkCost {
  @override
  NetworkCostLevel get current => NetworkCostLevel.unmetered;

  @override
  Stream<NetworkCostLevel> get changes => const Stream.empty();

  @override
  Future<void> dispose() async {}
}

void main() {
  group('InstalledSkinSeekStylesAdapter', () {
    late Directory tempDir;
    late SkinFiles files;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('skin-adapter-test-');
      files = SkinFiles(tempDir, clock: () => 100);
    });

    tearDown(() {
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });

    Future<String> writeSkinPkg(String installId, {Uint8List? thumb}) async {
      final png = thumb ?? pngBytes(16, 16);
      final preview = pngBytes(80, 32);
      final pkg = SkinPackage(
        manifestBytes: Uint8List.fromList(utf8.encode('{}')),
        manifestText: '{}',
        manifest: _manifest(),
        assets: {'t.png': png},
        seekbarPreview: SkinPreviewImages(light: preview, dark: preview),
        warnings: SkinWarnings.empty,
        sha256: 'a' * 64,
        size: 1024,
      );
      return files.write(installId, pkg);
    }

    test('refuses bad install ids and escaping packageDir names', () async {
      final goodId = _skinId(1);
      final goodDir = await writeSkinPkg(goodId);

      final result = buildInstalledSkinSeekStyles(
        [
          _view('../escape', name: 'BadTraversal', packageDir: goodDir),
          _view('not-a-skin-id', name: 'BadShape', packageDir: goodDir),
          _view(_skinId(2), name: 'BadPkgDir', packageDir: '../outside'),
          _view(goodId, name: 'Good', packageDir: goodDir),
        ],
        updateIds: const {},
        files: files,
      );

      expect(result.byId.keys, containsAll([goodId, _skinId(2)]));
      expect(result.byId.containsKey('../escape'), isFalse);
      expect(result.byId.containsKey('not-a-skin-id'), isFalse);

      final badPkg = result.byId[_skinId(2)]!;
      expect(badPkg.isReadable, isFalse);
      expect(badPkg.unreadable, UnreadableReason.broken);
      expect(badPkg.readAsset, isNull);
      expect(badPkg.readPreview, isNull);

      final good = result.byId[goodId]!;
      expect(good.isReadable, isTrue);
      expect(await good.readAsset!('t.png'), isNotNull);
      expect(await good.readPreview!('seekbar-light.png'), isNotNull);
      expect(await good.readPreview!('preview/seekbar-dark.png'), isNotNull);
    });

    test('refuses path escapes and oversized files in asset and preview reads', () async {
      final id = _skinId(1);
      final dir = await writeSkinPkg(id);
      final pkgPath = '${tempDir.path}/skins/$id/$dir';
      // Plant in-sandbox target files for EVERY escape path tested below so
      // each refusal proves validation blocked the read rather than ENOENT.
      final pkgRootSecret = File('$pkgPath/secret.png')
        ..writeAsBytesSync(pngBytes(16, 16));
      final nestedAsset = File('$pkgPath/assets/sub/t.png')
        ..parent.createSync(recursive: true)
        ..writeAsBytesSync(pngBytes(16, 16));
      final parentSecret = File('${tempDir.path}/skins/$id/secret.png')
        ..writeAsBytesSync(pngBytes(16, 16));
      final rootSecret = File('${tempDir.path}/skins/secret.png')
        ..writeAsBytesSync(pngBytes(16, 16));
      final absSecret = File('${tempDir.path}/abs.png')
        ..writeAsBytesSync(pngBytes(16, 16));
      // Also plant the interpolated paths (`$pkgPath/assets/$abs` and
      // `$pkgPath/$abs`) so removing path validation would actually read bytes.
      final concatAssetAbs = File('$pkgPath/assets/${absSecret.path}')
        ..parent.createSync(recursive: true)
        ..writeAsBytesSync(pngBytes(16, 16));
      final concatPreviewAbs = File('$pkgPath/${absSecret.path}')
        ..parent.createSync(recursive: true)
        ..writeAsBytesSync(pngBytes(16, 16));
      expect(pkgRootSecret.existsSync(), isTrue);
      expect(nestedAsset.existsSync(), isTrue);
      expect(parentSecret.existsSync(), isTrue);
      expect(rootSecret.existsSync(), isTrue);
      expect(absSecret.existsSync(), isTrue);
      expect(concatAssetAbs.existsSync(), isTrue);
      expect(concatPreviewAbs.existsSync(), isTrue);

      // Plant an oversized asset (> 512 KiB) and oversized preview (> 100 KiB).
      File('$pkgPath/assets/huge.png')
          .writeAsBytesSync(Uint8List(maxSeekbarImageBytes + 1));
      File('$pkgPath/huge-preview.png')
          .writeAsBytesSync(Uint8List(maxSkinPreviewBytes + 1));

      final spy = _SpySkinFileReader();
      final spyFiles = SkinFiles(tempDir, clock: () => 100, fileReader: spy);
      final styles = buildInstalledSkinSeekStyles(
        [_view(id, packageDir: dir)],
        updateIds: const {},
        files: spyFiles,
      );
      final style = styles.byId[id]!;

      // Escaping paths refused without ever reaching the bounded file reader.
      expect(await style.readAsset!('../secret.png'), isNull);
      expect(await style.readAsset!('../../secret.png'), isNull);
      expect(await style.readAsset!(absSecret.path), isNull);
      expect(await style.readAsset!('sub/t.png'), isNull);
      expect(await style.readPreview!('../secret.png'), isNull);
      expect(await style.readPreview!('preview/../../secret.png'), isNull);
      expect(await style.readPreview!(absSecret.path), isNull);
      expect(spy.openedPaths, isEmpty);
      expect(spy.lengthPaths, isEmpty);

      // Oversized files refused.
      expect(await style.readAsset!('huge.png'), isNull);
      expect(await style.readPreview!('huge-preview.png'), isNull);
    });

    test('refuses symlinks for asset file, preview file, assets dir, package dir, and install parent', () async {
      final id = _skinId(1);
      final dir = await writeSkinPkg(id);
      final outsideFile = File('${tempDir.path}/outside.png')
        ..writeAsBytesSync(pngBytes(16, 16));
      final pkgPath = '${tempDir.path}/skins/$id/$dir';

      // Symlinked asset leaf.
      Link('$pkgPath/assets/link.png').createSync(outsideFile.path);
      // Symlinked preview leaf.
      Link('$pkgPath/link-preview.png').createSync(outsideFile.path);
      // Symlinked preview/ subdirectory.
      final outsideDir = Directory('${tempDir.path}/outside-preview')
        ..createSync();
      File('${outsideDir.path}/dark.png').writeAsBytesSync(pngBytes(16, 16));
      Directory('$pkgPath/preview').deleteSync(recursive: true);
      Link('$pkgPath/preview').createSync(outsideDir.path);

      final styles = buildInstalledSkinSeekStyles(
        [_view(id, packageDir: dir)],
        updateIds: const {},
        files: files,
      );
      final style = styles.byId[id]!;
      expect(await style.readAsset!('link.png'), isNull);
      expect(await style.readPreview!('link-preview.png'), isNull);
      expect(await style.readPreview!('preview/dark.png'), isNull);

      // Symlinked assets/ subdirectory.
      final outsideAssets = Directory('${tempDir.path}/outside-assets')
        ..createSync();
      File('${outsideAssets.path}/t.png').writeAsBytesSync(pngBytes(16, 16));
      Directory('$pkgPath/assets').deleteSync(recursive: true);
      Link('$pkgPath/assets').createSync(outsideAssets.path);
      expect(await style.readAsset!('t.png'), isNull);

      // Symlinked package directory pointing at a clean target (real assets/
      // dir) so both asset and preview checks independently verify the
      // package-dir symlink refusal.
      final cleanTarget = Directory('${tempDir.path}/clean-pkg-target')
        ..createSync(recursive: true);
      File('${cleanTarget.path}/assets/t.png')
        ..parent.createSync(recursive: true)
        ..writeAsBytesSync(pngBytes(16, 16));
      File('${cleanTarget.path}/seekbar-light.png')
          .writeAsBytesSync(pngBytes(80, 32));
      final id2 = _skinId(2);
      Directory('${tempDir.path}/skins/$id2').createSync(recursive: true);
      Link('${tempDir.path}/skins/$id2/v1-200').createSync(cleanTarget.path);
      final styles2 = buildInstalledSkinSeekStyles(
        [_view(id2, packageDir: 'v1-200')],
        updateIds: const {},
        files: files,
      );
      expect(await styles2.byId[id2]!.readAsset!('t.png'), isNull);
      expect(
        await styles2.byId[id2]!.readPreview!('seekbar-light.png'),
        isNull,
      );

      // Symlinked install-parent directory (<skins>/<id3> -> outside dir).
      final id3 = _skinId(3);
      final outsideParent = Directory('${tempDir.path}/outside-parent/v1-300')
        ..createSync(recursive: true);
      File('${outsideParent.path}/assets/t.png')
        ..parent.createSync(recursive: true)
        ..writeAsBytesSync(pngBytes(16, 16));
      File('${outsideParent.path}/seekbar-light.png')
          .writeAsBytesSync(pngBytes(80, 32));
      Link('${tempDir.path}/skins/$id3')
          .createSync('${tempDir.path}/outside-parent');
      final styles3 = buildInstalledSkinSeekStyles(
        [_view(id3, packageDir: 'v1-300')],
        updateIds: const {},
        files: files,
      );
      expect(await styles3.byId[id3]!.readAsset!('t.png'), isNull);
      expect(
        await styles3.byId[id3]!.readPreview!('seekbar-light.png'),
        isNull,
      );
    });

    test('keeps previous value while refreshing (no flash to empty) and updates stamp to clear failures', () {
      final id = _skinId(1);
      var installedAsync = const AsyncValue<List<InstalledSkinView>>.loading();
      var updatesAsync = const AsyncValue<List<SkinUpdate>>.loading();

      final container = ProviderContainer(
        overrides: [
          installedSkinsProvider.overrideWith((_) => installedAsync),
          skinUpdatesProvider.overrideWith((_) => updatesAsync),
          skinFilesProvider.overrideWithValue(files),
          installedSkinSeekStylesOverride,
        ],
      );
      addTearDown(container.dispose);

      // Initial loading before any value has settled.
      expect(container.read(installedSkinSeekStylesProvider).isLoading, isTrue);

      // First settled snapshot.
      installedAsync = AsyncData([
        _view(id, version: 1, packageSha256: 'a' * 64, updatedAt: 100),
      ]);
      updatesAsync = const AsyncData([]);
      container.invalidate(installedSkinsProvider);
      container.invalidate(skinUpdatesProvider);

      final first = container.read(installedSkinSeekStylesProvider);
      expect(first.hasValue, isTrue);
      expect(first.requireValue.byId[id]?.version, 1);
      expect(first.requireValue.byId[id]?.sha256, 'a' * 64);
      expect(first.requireValue.byId[id]?.revision, 100);

      // Mark skin failed in session decode-failures set.
      final v1Style = first.requireValue.byId[id]!;
      container.read(skinDecodeFailuresProvider.notifier).markFailed(v1Style);
      expect(
        container.read(skinDecodeFailuresProvider).isFailed(v1Style),
        isTrue,
      );

      // Refresh starts -> installedSkinsProvider goes back to AsyncLoading.
      // Adapter keeps the previous settled value (no flash to empty or loading).
      installedAsync = const AsyncLoading();
      container.invalidate(installedSkinsProvider);
      final duringRefresh = container.read(installedSkinSeekStylesProvider);
      expect(duringRefresh.hasValue, isTrue);
      expect(duringRefresh.isLoading, isFalse);
      expect(duringRefresh.requireValue.byId[id], v1Style);

      // Update settles with a new sha256 -> stamp changes -> failure clears!
      installedAsync = AsyncData([
        _view(id, version: 1, packageSha256: 'b' * 64, updatedAt: 100),
      ]);
      container.invalidate(installedSkinsProvider);
      final afterShaChange = container.read(installedSkinSeekStylesProvider);
      expect(afterShaChange.requireValue.byId[id]?.sha256, 'b' * 64);
      expect(container.read(skinDecodeFailuresProvider).isEmpty, isTrue);

      // Re-fail, then change only revision (updatedAt) -> failure clears!
      final v1bStyle = afterShaChange.requireValue.byId[id]!;
      container.read(skinDecodeFailuresProvider.notifier).markFailed(v1bStyle);
      expect(
        container.read(skinDecodeFailuresProvider).isFailed(v1bStyle),
        isTrue,
      );
      installedAsync = AsyncData([
        _view(id, version: 1, packageSha256: 'b' * 64, updatedAt: 200),
      ]);
      container.invalidate(installedSkinsProvider);
      expect(
        container
            .read(installedSkinSeekStylesProvider)
            .requireValue
            .byId[id]
            ?.revision,
        200,
      );
      expect(container.read(skinDecodeFailuresProvider).isEmpty, isTrue);
    });

    test('keeps last good value on installed-skins stream error (falls back to Bars only when no value ever settled)', () {
      final id = _skinId(1);
      final settings = MemorySettingsStore()
        ..write(seekStyleChoiceSetting.key, SkinSeekStyle(id).wire);
      var installedAsync = const AsyncValue<List<InstalledSkinView>>.error(
        'initial failure',
        StackTrace.empty,
      );

      final container = ProviderContainer(
        overrides: [
          settingsStoreProvider.overrideWithValue(settings),
          installedSeekStylesProvider.overrideWith(
            () => _EmptyPluginSeekStyles(),
          ),
          installedSkinsProvider.overrideWith((_) => installedAsync),
          skinUpdatesProvider.overrideWith((_) => const AsyncData([])),
          skinFilesProvider.overrideWithValue(files),
          installedSkinSeekStylesOverride,
        ],
      );
      addTearDown(container.dispose);

      // Error before any value ever arrived -> AsyncError, main bar falls back to Bars.
      expect(container.read(installedSkinSeekStylesProvider).hasError, isTrue);
      expect(
        container.read(resolvedSeekStyleProvider).shownMain,
        const DrawnBuiltin(SeekBarStyle.bars),
      );

      // Settle with a good skin -> main bar shows the skin.
      installedAsync = AsyncData([_view(id, name: 'Neon')]);
      container.invalidate(installedSkinsProvider);
      expect(
        container
            .read(installedSkinSeekStylesProvider)
            .requireValue
            .byId[id]
            ?.name,
        'Neon',
      );
      expect(
        container.read(resolvedSeekStyleProvider).shownMain,
        isA<DrawnSkin>().having((d) => d.skin.installId, 'installId', id),
      );

      // Stream errors AFTER a settled value -> keeps last good value, does NOT fall back to Bars!
      installedAsync = AsyncError(
        StateError('db stream error'),
        StackTrace.empty,
      );
      container.invalidate(installedSkinsProvider);
      final afterErr = container.read(installedSkinSeekStylesProvider);
      expect(afterErr.hasValue, isTrue);
      expect(afterErr.hasError, isFalse);
      expect(afterErr.requireValue.byId[id]?.name, 'Neon');
      expect(
        container.read(resolvedSeekStyleProvider).shownMain,
        isA<DrawnSkin>().having((d) => d.skin.installId, 'installId', id),
      );
    });

    test('logs stream errors once per error even when keeping last good value, ignores unrelated rebuilds, and recovers after repeated errors', () async {
      final db = openTestDb();
      addTearDown(db.close);
      final id = _skinId(1);
      final rowsCtrl = StreamController<List<SkinRow>>.broadcast();
      addTearDown(rowsCtrl.close);
      var updatesAsync = const AsyncValue<List<SkinUpdate>>.data([]);

      final logs = <LogRecord>[];
      final logSub = Logger('skin_seek_source').onRecord.listen((record) {
        if (record.loggerName == 'skin_seek_source') logs.add(record);
      });
      addTearDown(logSub.cancel);

      SkinRow rowWithName(String name, {int updatedAt = 100}) => SkinRow(
        installId: id,
        id: 'neon',
        version: 1,
        parts: 'seekbar',
        origin: 'file',
        repoUrl: null,
        manifestJson: _manifestJson(id: 'neon', name: name),
        packageDir: 'v1-$updatedAt',
        packageSha256: 'a' * 64,
        size: 512,
        installedAt: 100,
        updatedAt: updatedAt,
        removedAt: null,
      );

      final container = ProviderContainer(
        retry: (_, _) => null,
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          installedSkinRowsProvider.overrideWith((_) => rowsCtrl.stream),
          skinActivityProvider.overrideWith(
            (_) => Stream.value(const SkinActivitySnapshot()),
          ),
          skinUpdatesProvider.overrideWith((_) => updatesAsync),
          skinFilesProvider.overrideWithValue(files),
          installedSkinSeekStylesOverride,
        ],
      );
      addTearDown(container.dispose);

      final sub = container.listen(installedSkinSeekStylesProvider, (_, _) {});
      addTearDown(sub.close);

      // Settle with initial row "Neon".
      rowsCtrl.add([rowWithName('Neon')]);
      await until(
        () => container.read(installedSkinSeekStylesProvider).hasValue,
        what: 'initial skin settled from stream',
      );
      expect(
        container
            .read(installedSkinSeekStylesProvider)
            .requireValue
            .byId[id]
            ?.name,
        'Neon',
      );
      expect(logs, isEmpty);

      // First real stream error -> keeps last good value AND logs warning once.
      rowsCtrl.addError(StateError('db stream failure 1'));
      await until(() => logs.length == 1, what: 'first stream error logged');
      final afterFirstErr = container.read(installedSkinSeekStylesProvider);
      expect(afterFirstErr.hasValue, isTrue);
      expect(afterFirstErr.hasError, isFalse);
      expect(afterFirstErr.requireValue.byId[id]?.name, 'Neon');
      expect(logs.single.message, contains('keeping last good value'));

      // Unrelated rebuild (skinUpdatesProvider changes while same stream
      // error stands) -> must NOT re-log the same error!
      updatesAsync = const AsyncLoading();
      container.invalidate(skinUpdatesProvider);
      expect(
        container
            .read(installedSkinSeekStylesProvider)
            .requireValue
            .byId[id]
            ?.name,
        'Neon',
      );
      expect(logs, hasLength(1));

      // Second real stream error -> logs a second time, still keeps Neon.
      rowsCtrl.addError(StateError('db stream failure 2'));
      await until(() => logs.length == 2, what: 'second stream error logged');
      expect(
        container
            .read(installedSkinSeekStylesProvider)
            .requireValue
            .byId[id]
            ?.name,
        'Neon',
      );

      // Stream recovers with updated row -> adapter publishes new skin!
      rowsCtrl.add([rowWithName('Neon Recovered', updatedAt: 200)]);
      await until(
        () =>
            container
                .read(installedSkinSeekStylesProvider)
                .value
                ?.byId[id]
                ?.name ==
            'Neon Recovered',
        what: 'recovered skin after stream errors',
      );
      expect(
        container
            .read(installedSkinSeekStylesProvider)
            .requireValue
            .byId[id]
            ?.name,
        'Neon Recovered',
      );
      expect(logs, hasLength(2));
    });
  });

  group('startup random-off on removal', () {
    testWidgets(
      'buildHilodyRoot keeps seekRandomStateProvider alive so removing a skin turns random off without opening the seek bar page or creating the player',
      (tester) async {
        final db = openTestDb();
        addTearDown(() => tester.runAsync(db.close));
        final dir = await tester.runAsync(
          () => Directory.systemTemp.createTemp('skin-boot-random-'),
        );
        addTearDown(() => tester.runAsync(() => dir!.delete(recursive: true)));

        final id1 = _skinId(1);
        final id2 = _skinId(2);
        final files = SkinFiles(dir!, clock: () => 100);
        final rows = SkinRows(db, clock: () => 100);
        final settings = MemorySettingsStore();
        await settings.write(seekSkinRandomSetting.key, true);
        await settings.write(
          seekSkinBeforeRandomSetting.key,
          const BuiltinSeekStyle(SeekBarStyle.squiggle).wire,
        );
        await settings.write(
          seekStyleChoiceSetting.key,
          const BuiltinSeekStyle(SeekBarStyle.squiggle).wire,
        );

        Future<void> installSkin(
          String installId,
          String id,
          String name, {
          required String sha256,
        }) async {
          final json = _manifestJson(id: id, name: name);
          final preview = pngBytes(80, 32);
          final pkg = SkinPackage(
            manifestBytes: Uint8List.fromList(utf8.encode(json)),
            manifestText: json,
            manifest: _manifest(
              id: id,
              name: name,
              previewDark: 'seekbar-dark.png',
            ),
            assets: const {},
            seekbarPreview: SkinPreviewImages(light: preview, dark: preview),
            warnings: SkinWarnings.empty,
            sha256: sha256,
            size: 512,
          );
          final pkgDir = await files.write(installId, pkg);
          await rows.installOrRevive(
            installId,
            SkinDraft.fromPackage(pkg, packageDir: pkgDir),
            const SkinSource.file(),
          );
        }

        final sha1 = '1' * 64;
        final sha2 = '2' * 64;
        await tester.runAsync(() async {
          await installSkin(id1, 'alpha', 'Alpha', sha256: sha1);
          await installSkin(id2, 'beta', 'Beta', sha256: sha2);
        });

        var playerCreated = false;
        late WidgetRef capturedRef;
        await tester.pumpWidget(
          buildHilodyRoot(
            started: BootstrapResult(
              nativeVersions: 'test',
              paths: TestAppPaths.single(dir),
              settings: settings,
              deviceId: 'test-device',
              database: db,
              registry: ExtensionRegistry(),
            ),
            fontRegistrar: FontRegistrar(),
            resolveWindowMode: () async => false,
            edgeToEdge: false,
            overrides: [
              networkCostProvider.overrideWithValue(_FakeNetworkCost()),
              playerControllerProvider.overrideWith((_) {
                playerCreated = true;
                throw StateError('player must not be created during bootstrap');
              }),
            ],
            child: Consumer(
              builder: (_, ref, _) {
                capturedRef = ref;
                return const SizedBox.shrink();
              },
            ),
          ),
        );

        try {
          // Wait for startup scan + installedSkinSeekStylesProvider to settle
          // with both skins (do NOT read seekRandomStateProvider here, so this
          // test proves buildHilodyRoot itself builds and keeps it alive).
          await pumpUntil(
            tester,
            () =>
                capturedRef.read(installedSkinSeekStylesProvider).hasValue &&
                capturedRef
                        .read(installedSkinSeekStylesProvider)
                        .requireValue
                        .list
                        .length ==
                    2,
            what: 'both skins loaded at startup',
          );
          expect(playerCreated, isFalse);
          expect(capturedRef.read(seekSkinRandomProvider), isTrue);
          // Real DB package_sha256 flows end-to-end into the runtime style stamp.
          final loadedStyles = capturedRef
              .read(installedSkinSeekStylesProvider)
              .requireValue;
          expect(loadedStyles.byId[id1]?.sha256, sha1);
          expect(loadedStyles.byId[id2]?.sha256, sha2);

          // Remove one skin directly in storage (simulating removal from Kho
          // skin while SeekBarSkinsPage was never opened).
          await tester.runAsync(() => rows.remove(id1));

          await pumpUntil(
            tester,
            () => !capturedRef.read(seekSkinRandomProvider),
            what: 'random mode turned off after removal left <2 skins',
          );
          expect(capturedRef.read(seekSkinRandomProvider), isFalse);
          expect(
            capturedRef.read(seekStyleChoiceProvider),
            const BuiltinSeekStyle(SeekBarStyle.squiggle),
          );
          expect(playerCreated, isFalse);
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.runAsync(pumpEventQueue);
          await tester.pump(const Duration(milliseconds: 1));
        }
      },
    );

    testWidgets(
      'buildHilodyRoot with random off does zero store or queue work, then enabling random and removing turns random off; manual skin style still resolves',
      (tester) async {
        final db = openTestDb();
        addTearDown(() => tester.runAsync(db.close));
        final dir = await tester.runAsync(
          () => Directory.systemTemp.createTemp('skin-boot-random-off-'),
        );
        addTearDown(() => tester.runAsync(() => dir!.delete(recursive: true)));

        final id1 = _skinId(1);
        final id2 = _skinId(2);
        final files = SkinFiles(dir!, clock: () => 100);
        final rows = SkinRows(db, clock: () => 100);
        final settings = MemorySettingsStore();

        Future<void> installSkin(
          String installId,
          String id,
          String name,
          String sha256,
        ) async {
          final json = _manifestJson(id: id, name: name);
          final preview = pngBytes(80, 32);
          final pkg = SkinPackage(
            manifestBytes: Uint8List.fromList(utf8.encode(json)),
            manifestText: json,
            manifest: _manifest(
              id: id,
              name: name,
              previewDark: 'seekbar-dark.png',
            ),
            assets: const {},
            seekbarPreview: SkinPreviewImages(light: preview, dark: preview),
            warnings: SkinWarnings.empty,
            sha256: sha256,
            size: 512,
          );
          final pkgDir = await files.write(installId, pkg);
          await rows.installOrRevive(
            installId,
            SkinDraft.fromPackage(pkg, packageDir: pkgDir),
            const SkinSource.file(),
          );
        }

        await tester.runAsync(() async {
          await installSkin(id1, 'alpha', 'Alpha', '3' * 64);
          await installSkin(id2, 'beta', 'Beta', '4' * 64);
        });

        var installedBuilds = 0;
        var updatesBuilds = 0;
        var activityBuilds = 0;
        var queuePairBuilds = 0;
        var playerCreated = false;
        late WidgetRef capturedRef;

        await tester.pumpWidget(
          buildHilodyRoot(
            started: BootstrapResult(
              nativeVersions: 'test',
              paths: TestAppPaths.single(dir),
              settings: settings,
              deviceId: 'test-device',
              database: db,
              registry: ExtensionRegistry(),
            ),
            fontRegistrar: FontRegistrar(),
            resolveWindowMode: () async => false,
            edgeToEdge: false,
            overrides: [
              networkCostProvider.overrideWithValue(_FakeNetworkCost()),
              cloudPlayTouchBootstrapProvider.overrideWithValue(null),
              playerCreatedProvider.overrideWithValue(true),
              playerControllerProvider.overrideWith((_) {
                playerCreated = true;
                throw StateError('player must not be created');
              }),
              installedSkinRowsProvider.overrideWith((ref) {
                installedBuilds++;
                return ref.watch(skinRowsProvider).watchLive();
              }),
              skinUpdatesProvider.overrideWith((ref) {
                updatesBuilds++;
                return const AsyncData(<SkinUpdate>[]);
              }),
              skinActivityProvider.overrideWith((ref) {
                activityBuilds++;
                return Stream.value(const SkinActivitySnapshot());
              }),
              seekRandomQueuePairProvider.overrideWith((ref) {
                queuePairBuilds++;
                return SeekRandomQueuePair.none;
              }),
            ],
            child: Consumer(
              builder: (_, ref, _) {
                capturedRef = ref;
                return const SizedBox.shrink();
              },
            ),
          ),
        );

        try {
          await tester.pump();
          await tester.runAsync(pumpEventQueue);
          await tester.pump();

          // Random is off: startup listener keeps all store, activity, and
          // queue-pair providers completely untouched even when playerCreated
          // is true.
          expect(installedBuilds, 0);
          expect(updatesBuilds, 0);
          expect(activityBuilds, 0);
          expect(queuePairBuilds, 0);
          expect(playerCreated, isFalse);

          // Enable random: subscriptions attach, baseline initializes, and
          // removing one skin turns random off automatically.
          await capturedRef.read(seekSkinRandomProvider.notifier).set(true);
          await pumpUntil(
            tester,
            () =>
                capturedRef.read(installedSkinSeekStylesProvider).hasValue &&
                capturedRef
                        .read(installedSkinSeekStylesProvider)
                        .requireValue
                        .list
                        .length ==
                    2 &&
                capturedRef.read(seekRandomStateProvider).active,
            what: 'random mode became active after enabling',
          );
          expect(installedBuilds, greaterThan(0));
          expect(queuePairBuilds, greaterThan(0));

          await tester.runAsync(() => rows.remove(id1));
          await pumpUntil(
            tester,
            () => !capturedRef.read(seekSkinRandomProvider),
            what: 'random turned off after removing skin down to 1',
          );
          expect(capturedRef.read(seekSkinRandomProvider), isFalse);

          // With random off again, a manual `skin:` main style still resolves
          // through the adapter.
          await capturedRef
              .read(seekStyleChoiceProvider.notifier)
              .set(SkinSeekStyle(id2));
          await tester.pump();
          final mainDraw = capturedRef.read(seekRandomMainDrawProvider);
          expect(mainDraw?.skin?.installId, id2);
          expect(playerCreated, isFalse);
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.runAsync(pumpEventQueue);
          await tester.pump(const Duration(milliseconds: 1));
        }
      },
    );

    testWidgets(
      'cold-start buildHilodyRoot with stored skin: main style and random off draws the skin from the first frame without flashing Bars',
      (tester) async {
        final db = openTestDb();
        addTearDown(() => tester.runAsync(db.close));
        final dir = await tester.runAsync(
          () => Directory.systemTemp.createTemp('skin-boot-cold-manual-'),
        );
        addTearDown(() => tester.runAsync(() => dir!.delete(recursive: true)));

        final id = _skinId(1);
        final files = SkinFiles(dir!, clock: () => 100);
        final rows = SkinRows(db, clock: () => 100);
        final settings = MemorySettingsStore();
        await settings.write(seekSkinRandomSetting.key, false);
        await settings.write(
          seekStyleChoiceSetting.key,
          SkinSeekStyle(id).wire,
        );

        final thumbBytes = pngBytes(16, 16);
        final previewBytes = pngBytes(80, 32);
        const primaryHex = 0x22CC88;
        final manifestJson = jsonEncode({
          'schema': 1,
          'id': 'aurora',
          'version': 1,
          'name': 'Aurora',
          'author': 'hilody',
          'license': 'CC0-1.0',
          'description': 'Cold start manual skin',
          'preview': {
            'seekbar': {
              'light': 'seekbar-light.png',
              'dark': 'seekbar-dark.png',
            },
          },
          'seekbar': {
            'track': {'kind': 'flat'},
            'colors': {'primary': '#22CC88'},
            'thumb': {
              'image': 'assets/t.png',
              'size': [16, 16],
              'anchor': [0.5, 0.5],
            },
          },
        });
        final pkg = SkinPackage(
          manifestBytes: Uint8List.fromList(utf8.encode(manifestJson)),
          manifestText: manifestJson,
          manifest: const SkinManifest(
            schema: 1,
            id: 'aurora',
            version: 1,
            name: 'Aurora',
            author: 'hilody',
            license: 'CC0-1.0',
            description: 'Cold start manual skin',
            seekbarPreview: SkinPreviewPaths(
              light: 'seekbar-light.png',
              dark: 'seekbar-dark.png',
            ),
            seekbar: SeekbarSpec(
              track: FlatTrack(),
              primary: SkinRgbColor(primaryHex),
              thumb: SpriteThumb(
                image: 'assets/t.png',
                width: 16,
                height: 16,
                anchorX: 0.5,
                anchorY: 0.5,
              ),
            ),
          ),
          assets: {'t.png': thumbBytes},
          seekbarPreview: SkinPreviewImages(
            light: previewBytes,
            dark: previewBytes,
          ),
          warnings: SkinWarnings.empty,
          sha256: '5' * 64,
          size: 1024,
        );
        await tester.runAsync(() async {
          final pkgDir = await files.write(id, pkg);
          await rows.installOrRevive(
            id,
            SkinDraft.fromPackage(pkg, packageDir: pkgDir),
            const SkinSource.file(),
          );
        });

        final codec = FakeCodecFactory();
        late WidgetRef capturedRef;
        await tester.pumpWidget(
          buildHilodyRoot(
            started: BootstrapResult(
              nativeVersions: 'test',
              paths: TestAppPaths.single(dir),
              settings: settings,
              deviceId: 'test-device',
              database: db,
              registry: ExtensionRegistry(),
            ),
            fontRegistrar: FontRegistrar(),
            resolveWindowMode: () async => false,
            edgeToEdge: false,
            overrides: [
              networkCostProvider.overrideWithValue(_FakeNetworkCost()),
              cloudPlayTouchBootstrapProvider.overrideWithValue(null),
              seekSkinLoaderProvider.overrideWithValue(codec.loader()),
              playbackPositionProvider.overrideWith(
                (_) => Stream.value(
                  const PlaybackPosition(
                    entryId: 1,
                    position: Duration(seconds: 10),
                    duration: Duration(minutes: 4),
                  ),
                ),
              ),
              nowPlayingProvider.overrideWith(
                (_) => Stream.value(const NowPlaying(entryId: 1)),
              ),
              isPlayingProvider.overrideWithValue(false),
              isWaitingForSoundProvider.overrideWithValue(false),
            ],
            child: MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: Scaffold(
                body: Consumer(
                  builder: (_, ref, _) {
                    capturedRef = ref;
                    return const Align(child: PlaybackWaveformSeekBar());
                  },
                ),
              ),
            ),
          ),
        );

        try {
          // Frame 1: random is off, skin is loading -> must NOT flash built-in Bars.
          expect(capturedRef.read(seekSkinRandomProvider), isFalse);
          expect(find.byType(KWaveformSeekBar), findsNothing);

          // Once startup DB + asset decode settle, the skin is drawn directly.
          await pumpUntil(
            tester,
            () =>
                find.byType(KFlatStyledSeekBar).evaluate().isNotEmpty &&
                tester
                        .widget<KFlatStyledSeekBar>(
                          find.byType(KFlatStyledSeekBar),
                        )
                        .skin
                        ?.skin
                        .thumb !=
                    null,
            what: 'cold-start skin drawn with decoded thumb sprite',
          );

          final bar = tester.widget<KFlatStyledSeekBar>(
            find.byType(KFlatStyledSeekBar),
          );
          expect(capturedRef.read(seekSkinRandomProvider), isFalse);
          expect(capturedRef.read(seekStyleChoiceProvider), SkinSeekStyle(id));
          expect(bar.skin?.skin.thumb, isNotNull);
          expect(bar.look.colors?.a, const Color(0xFF22CC88));
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.runAsync(pumpEventQueue);
          await tester.pump(const Duration(milliseconds: 1));
        }
      },
    );
  });
}

class _SpySkinFileReader implements SkinFileReader {
  final lengthPaths = <String>[];
  final openedPaths = <String>[];

  @override
  Future<int> length(File file) {
    lengthPaths.add(file.path);
    return file.length();
  }

  @override
  Future<SkinReadHandle> open(File file) async {
    openedPaths.add(file.path);
    final raf = await file.open(mode: FileMode.read);
    return _SpyReadHandle(raf);
  }
}

class _SpyReadHandle implements SkinReadHandle {
  _SpyReadHandle(this._raf);

  final RandomAccessFile _raf;

  @override
  Future<Uint8List> read(int count) => _raf.read(count);

  @override
  Future<void> close() => _raf.close();
}

class _EmptyPluginSeekStyles extends InstalledSeekStylesNotifier {
  @override
  AsyncValue<InstalledSeekStyles> build() =>
      AsyncData(InstalledSeekStyles.empty);
}
