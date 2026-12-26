import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show FontLoader, rootBundle;
import 'package:flutter/widgets.dart' show Locale, RawImage, Size;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/domain/seek_style_choice.dart';
import 'package:hilody/src/plugins/domain/package/seekbar_spec.dart';
import 'package:hilody/src/plugins/domain/skins/skin_store_models.dart';
import 'package:hilody/src/plugins/state/skins/skin_ops.dart';
import 'package:hilody/src/plugins/state/store_view_models.dart';
import 'package:hilody/src/plugins/state/suggested_repos_provider.dart';
import 'package:hilody/src/screens/skins/preview/skin_preview_target.dart';

import '../../support/async_settle.dart';
import '../../support/memory_settings_store.dart';
import 'support/skin_store_fixtures.dart';

const _shotsDir = String.fromEnvironment('SKIN_SHOTS_DIR');

Future<void> _loadFonts() async {
  final nunito = FontLoader('Nunito');
  for (final weight in ['Regular', 'Medium', 'Bold']) {
    final bytes = File('assets/fonts/Nunito-$weight.ttf').readAsBytesSync();
    nunito.addFont(Future.value(ByteData.sublistView(bytes)));
  }
  await nunito.load();

  for (final (family, asset) in [
    (
      'packages/fluentui_system_icons/FluentSystemIcons-Regular',
      'packages/fluentui_system_icons/fonts/FluentSystemIcons-Regular.ttf',
    ),
    (
      'packages/fluentui_system_icons/FluentSystemIcons-Filled',
      'packages/fluentui_system_icons/fonts/FluentSystemIcons-Filled.ttf',
    ),
  ]) {
    try {
      final data = await rootBundle.load(asset);
      final loader = FontLoader(family)..addFont(Future.value(data));
      await loader.load();
    } on Object {
      // Optional icon font in tests.
    }
  }
}

Future<void> _waitForPreviewImages(WidgetTester tester) async {
  await pumpUntil(tester, () {
    final images = find.byType(RawImage).evaluate();
    if (images.isEmpty) return true;
    return images.every((e) => (e.widget as RawImage).image != null);
  }, what: 'skin preview images decode');
  await tester.pump();
}

Future<void> _saveShot(WidgetTester tester, String fileName) async {
  if (_shotsDir.isEmpty) return;
  final layer = tester.binding.renderViews.single.debugLayer! as OffsetLayer;
  final size = tester.view.physicalSize / tester.view.devicePixelRatio;
  await tester.runAsync(() async {
    final image = await layer.toImage(Offset.zero & size);
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      final dir = Directory(_shotsDir);
      await dir.create(recursive: true);
      await File('${dir.path}/$fileName')
          .writeAsBytes(data!.buffer.asUint8List());
    } finally {
      image.dispose();
    }
  });
}

Future<Map<String, Uint8List>> _samplePreviews(WidgetTester tester) async {
  final map = <String, Uint8List>{};
  await tester.runAsync(() async {
    map[skinInstallIdOf(1)] = await solidPreviewPng(
      color: const ui.Color(0xFF1F6E8C),
    );
    map[skinInstallIdOf(2)] = await solidPreviewPng(
      color: const ui.Color(0xFFD63AF9),
    );
    map[skinInstallIdOf(3)] = await solidPreviewPng(
      color: const ui.Color(0xFF4CAF50),
    );
    map['https://skins.example/aurora-light.png'] = await solidPreviewPng(
      color: const ui.Color(0xFF00B4D8),
    );
    map['https://skins.example/sunset-light.png'] = await solidPreviewPng(
      color: const ui.Color(0xFFE76F51),
    );
  });
  return map;
}

List<SkinStoreItem> _richItems() => [
  skinStoreItemOf(
    1,
    id: 'vinyl',
    name: 'Đĩa than',
    state: SkinStoreItemState.updateAvailable,
    author: 'hilody',
    version: 2,
    installedVersion: 1,
    size: 2048,
    track: const FlatTrack(),
  ),
  skinStoreItemOf(
    2,
    id: 'neon',
    name: 'Neon',
    state: SkinStoreItemState.installed,
    author: 'hilody',
    description:
        'Vạch dày, hồng sang xanh, phát sáng. Không có ảnh, chỉ khai báo.',
    size: 2048,
    track: const WaveTrack(kind: WaveKind.bars),
  ),
  skinStoreItemOf(
    3,
    id: 'snail',
    name: 'Ốc sên',
    state: SkinStoreItemState.installed,
    author: 'hilody',
    size: 10240,
    track: const FlatTrack(),
  ),
  skinStoreItemOf(
    4,
    id: 'aurora',
    name: 'Cực quang',
    state: SkinStoreItemState.notInstalled,
    author: 'maya',
    size: 8192,
    sourceRepoId: 2,
    sourceRepoName: 'Skin cộng đồng',
    sourceRepoUrl: 'https://skins.example.org/skins.json',
  ),
  skinStoreItemOf(
    5,
    id: 'sunset',
    name: 'Hoàng hôn',
    state: SkinStoreItemState.notInstalled,
    author: 'hilody',
    size: 6144,
  ),
];

const _repos = [
  RepoView(
    id: 1,
    name: 'Hilody',
    url: hilodySkinsRepoUrl,
    pluginCount: 0,
    skinCount: 4,
  ),
  RepoView(
    id: 2,
    name: 'Skin cộng đồng',
    url: 'https://skins.example.org/skins.json',
    pluginCount: 0,
    skinCount: 1,
  ),
];

void main() {
  setUpAll(_loadFonts);

  for (final (shell, size) in [
    ('mobile', const Size(412, 915)),
    ('desktop', const Size(1280, 860)),
  ]) {
    testWidgets('$shell: store screenshot', (tester) async {
      final previews = await _samplePreviews(tester);
      final store = MemorySettingsStore();
      await store.write(
        seekStyleChoiceSetting.key,
        SkinSeekStyle(skinInstallIdOf(2)).wire,
      );
      final fixture = SkinStoreFixture(
        repos: _repos,
        items: _richItems(),
        previewBytes: previews,
      );
      await pumpSkinStore(
        tester,
        fixture,
        size: size,
        locale: const Locale('vi'),
        store: store,
      );
      await _waitForPreviewImages(tester);
      expect(find.text('Cửa hàng skin'), findsOneWidget);
      await _saveShot(tester, '$shell-store.png');
    });

    testWidgets('$shell: empty store screenshot', (tester) async {
      final previews = await _samplePreviews(tester);
      final fixture = SkinStoreFixture(
        suggestions: builtInSuggestedRepos,
        repos: const [],
        items: _richItems().where((i) => i.installed != null).toList(),
        previewBytes: previews,
      );
      await pumpSkinStore(
        tester,
        fixture,
        size: size,
        locale: const Locale('vi'),
      );
      await _waitForPreviewImages(tester);
      expect(find.text('Chưa có repository nào'), findsOneWidget);
      expect(find.text('Hilody skin'), findsOneWidget);
      await _saveShot(tester, '$shell-empty.png');
    });

    testWidgets('$shell: Xem thử screenshot', (tester) async {
      final fixture = SkinStoreFixture(repos: _repos, items: _richItems());
      await pumpSkinPreview(
        tester,
        fixture,
        target: InstalledSkinPreviewTarget(skinInstallIdOf(2)),
        size: size,
        locale: const Locale('vi'),
        reduceMotion: true,
      );
      await tester.pumpAndSettle();
      expect(find.text('Xem thử'), findsOneWidget);
      expect(find.text('Neon'), findsOneWidget);
      await _saveShot(tester, '$shell-preview.png');
    });
  }
}
