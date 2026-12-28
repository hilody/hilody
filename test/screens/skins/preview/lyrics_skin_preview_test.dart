import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:archive/archive.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/lyrics/domain/lyrics_style_choice.dart';
import 'package:hilody/src/lyrics/state/lyrics_scene_provider.dart';
import 'package:hilody/src/lyrics/state/lyrics_settings.dart';
import 'package:hilody/src/lyrics/ui/lyrics_spinner.dart';
import 'package:hilody/src/lyrics/ui/lyrics_line.dart';
import 'package:hilody/src/lyrics/ui/synced_lyrics_view.dart';
import 'package:hilody/src/lyrics/ui/style/code_font.dart';
import 'package:hilody/src/lyrics/ui/style/scene_layer.dart';
import 'package:hilody/src/platform/domain/document_picker.dart';
import 'package:hilody/src/platform/state/document_picker_provider.dart';
import 'package:hilody/src/playback/domain/seek_style_choice.dart';
import 'package:hilody/src/playback/state/playback_position_provider.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/playback/state/seek_bar_style_provider.dart';
import 'package:hilody/src/plugins/domain/install/install_result.dart';
import 'package:hilody/src/plugins/domain/package/lyrics_spec.dart';
import 'package:hilody/src/plugins/domain/package/seekbar_spec.dart';
import 'package:hilody/src/plugins/domain/package/skin_warning.dart';
import 'package:hilody/src/plugins/domain/skins/skin_install_result.dart';
import 'package:hilody/src/plugins/domain/skins/skin_install_rules.dart';
import 'package:hilody/src/plugins/domain/skins/skin_manifest.dart';
import 'package:hilody/src/plugins/domain/skins/skin_manifest_parser.dart';
import 'package:hilody/src/plugins/domain/skins/skin_package.dart';
import 'package:hilody/src/plugins/domain/skins/skin_preview_archive.dart';
import 'package:hilody/src/plugins/domain/skins/skin_store_models.dart';
import 'package:hilody/src/plugins/state/skins/installed_skin_lyrics_source.dart';
import 'package:hilody/src/screens/skins/parts/skin_part_screen.dart';
import 'package:hilody/src/screens/skins/preview/lyrics_preview_frame.dart';
import 'package:hilody/src/screens/skins/preview/skin_preview_capture.dart';
import 'package:hilody/src/screens/skins/preview/skin_preview_controls.dart';
import 'package:hilody/src/lyrics/ui/style/dialog_box.dart';
import 'package:hilody/src/lyrics/ui/style/dialog_art.dart';
import 'package:hilody/src/lyrics/ui/style/dialog_skin_art.dart';
import 'package:hilody/src/lyrics/ui/style/dialog_stage.dart';
import 'package:hilody/src/lyrics/ui/style/dialog_still.dart';
import 'package:hilody/src/screens/skins/preview/skin_preview_stage.dart';
import 'package:hilody/src/screens/skins/preview/skin_preview_stage_area.dart';
import 'package:hilody/src/screens/skins/preview/skin_preview_target.dart';
import 'package:hilody/src/playback/state/installed_skin_seek_styles_provider.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/async_settle.dart';
import '../../../support/memory_settings_store.dart';
import '../../settings/support/settings_host.dart';
import '../support/skin_store_fixtures.dart';

final _id = skinInstallIdOf(7);

/// A package with both parts when [set].
SkinStoreItem _item({
  bool set = false,
  SkinUnreadableReason? unreadable,
  String lyrics = '{"kind":"chat"}',
}) {
  final read = parseSkinManifest(
    '{"schema":1,"id":"letters","version":1,"name":"Letters",'
    '"license":"CC0","lyrics":$lyrics}',
  ).fold((m) => m.manifest, (e) => throw StateError('$e'));
  final manifest = !set
      ? read
      : SkinManifest(
          schema: 1,
          id: 'letters',
          version: 1,
          name: 'Letters',
          author: '',
          license: 'CC0',
          description: '',
          parts: {...sampleSkinManifest().parts, ...read.parts},
        );
  final parts = [if (set) 'seekbar', 'lyrics'];
  return SkinStoreItem(
    installId: _id,
    id: 'letters',
    name: 'Letters',
    author: '',
    description: '',
    version: 1,
    parts: parts,
    state: SkinStoreItemState.installed,
    installed: InstalledSkinView(
      installId: _id,
      id: 'letters',
      version: 1,
      parts: parts,
      name: 'Letters',
      author: '',
      description: '',
      license: 'CC0',
      size: 1,
      origin: null,
      repoUrl: null,
      packageDir: 'v1-1',
      installedAt: 1,
      updatedAt: 1,
      manifest: manifest,
      unreadableReason: unreadable,
    ),
  );
}

// reuse-ok: test-fake: the shared picker fake has no export and keeps no bytes
class _Exports extends Fake implements DocumentPicker {
  Uint8List? zip;

  @override
  DocumentExport get exportDocument => (name, bytes) async {
    zip = bytes;
    return name;
  };
}

Future<ui.Image> _square() {
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawRect(const Rect.fromLTWH(0, 0, 48, 48), Paint());
  return recorder.endRecording().toImage(48, 48);
}

Future<Uint8List> _green() async {
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawRect(
    const Rect.fromLTWH(0, 0, 168, 360),
    Paint()..color = const Color(0xFF00FF00),
  );
  final image = await recorder.endRecording().toImage(168, 360);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return data!.buffer.asUint8List();
}

void main() {
  testWidgets('a lyrics-only skin runs on a sample song of its own, then Use '
      'chooses it', (tester) async {
    // Every read of the player by the preview.
    var player = 0;
    final h = await pumpSkinPreview(
      tester,
      SkinStoreFixture(items: [_item()]),
      target: InstalledSkinPreviewTarget(_id),
      extraOverrides: [
        playerControllerProvider.overrideWith((ref) {
          player++;
          throw StateError('the preview touched the player');
        }),
        playbackPositionProvider.overrideWith((ref) {
          player++;
          return const Stream.empty();
        }),
      ],
    );
    final seek = h.container.read(seekStyleChoiceProvider);
    expect(find.byType(SyncedLyricsView), findsOneWidget);
    expect(find.byType(SkinPreviewStage), findsNothing);

    Finder sung(int index) => find.byWidgetPredicate(
      (w) => w is LyricsLine && w.index == index && w.active.value == index,
    );
    // The pretend clock takes a frame at a time.
    for (var i = 0; i < 100; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(sung(1), findsOneWidget);

    await tester.tap(find.text('I keep the window open wide'));
    await tester.tap(find.text('City lights are waking one by one'));
    await tester.pump();
    expect(sung(0), findsOneWidget);

    expect(find.text('Đèn phố thức dậy từng ngọn một'), findsNothing);
    await tester.tap(find.text('Translated'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('Đèn phố thức dậy từng ngọn một'), findsOneWidget);

    await tester.tap(find.text('Use'));
    await tester.pump();
    expect(h.container.read(lyricsStyleChoiceProvider), SkinLyricsStyle(_id));
    expect(h.container.read(seekStyleChoiceProvider), seek);
    expect(player, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the sample song of a dialog skin shows its translation in the '
      'box', (tester) async {
    await pumpSkinPreview(
      tester,
      SkinStoreFixture(items: [_item(lyrics: '{"kind":"dialog"}')]),
      target: InstalledSkinPreviewTarget(_id),
      extraOverrides: [
        installedLyricsSkinsSourceProvider.overrideWithBuild(
          (ref, _) => const AsyncData([]),
        ),
        // The box of the preview goes by the pretend clock, not the player.
        isPlayingProvider.overrideWith(
          (ref) => throw StateError('the preview touched the player'),
        ),
      ],
    );
    final box = find.byType(DialogBox);
    // Into the first line.
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    Finder said(String text) =>
        find.descendant(of: box, matching: find.text(text));
    expect(said('Đèn phố thức dậy từng ngọn một'), findsNothing);
    await tester.tap(find.text('Translated'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(said('Đèn phố thức dậy từng ngọn một'), findsOneWidget);
  });

  testWidgets('the preview of a dialog skin names a singer and keeps its log '
      'button clear of the full screen one', (tester) async {
    await pumpSkinPreview(
      tester,
      SkinStoreFixture(items: [_item(lyrics: '{"kind":"dialog"}')]),
      target: InstalledSkinPreviewTarget(_id),
      extraOverrides: [
        installedLyricsSkinsSourceProvider.overrideWithBuild(
          (ref, _) => const AsyncData([]),
        ),
      ],
    );
    expect(
      find.descendant(
        of: find.byType(DialogBox),
        matching: find.text('Ed Sheeran'),
      ),
      findsOneWidget,
    );
    final log = tester.getRect(find.byKey(dialogLogButtonKey));
    final full = tester.getRect(find.byType(PreviewFullscreenButton));
    expect(log.overlaps(full), isFalse, reason: '$log $full');
  });

  testWidgets('a set takes both parts at once, and Undo gives both back', (
    tester,
  ) async {
    final h = await pumpSkinPreview(
      tester,
      SkinStoreFixture(items: [_item(set: true)]),
      target: InstalledSkinPreviewTarget(_id, part: 'lyrics'),
    );
    final lyrics = h.container.read(lyricsStyleChoiceProvider);
    final seek = h.container.read(seekStyleChoiceProvider);
    expect(find.text('Lyrics only'), findsOneWidget);

    await tester.tap(find.text('Use the whole set'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 750));
    expect(h.container.read(lyricsStyleChoiceProvider), SkinLyricsStyle(_id));
    expect(h.container.read(seekStyleChoiceProvider), SkinSeekStyle(_id));
    expect(find.text('Using the whole set'), findsOneWidget);
    expect(find.text('Lyrics only'), findsNothing);

    await tester.tap(find.text('Undo'));
    await tester.pump();
    expect(h.container.read(lyricsStyleChoiceProvider), lyrics);
    expect(h.container.read(seekStyleChoiceProvider), seek);

    await tester.tap(find.text('Lyrics only'));
    await tester.pump();
    expect(h.container.read(lyricsStyleChoiceProvider), SkinLyricsStyle(_id));
    expect(h.container.read(seekStyleChoiceProvider), seek);
    expect(find.text('Using the lyrics part.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 10));
  });

  for (final (from, part, only) in const [
    ('the seek bar', 'seekbar', 'Seek bar only'),
    ('no part', null, 'Lyrics only'),
  ]) {
    testWidgets('a set opened from $from runs its lyrics over its seek bar and '
        'offers "$only"', (tester) async {
      final h = await pumpSkinPreview(
        tester,
        SkinStoreFixture(items: [_item(set: true)]),
        target: InstalledSkinPreviewTarget(_id, part: part),
      );
      final lyrics = h.container.read(lyricsStyleChoiceProvider);
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(SyncedLyricsView), findsOneWidget);
      expect(find.byType(PreviewSeekBar), findsOneWidget);
      expect(find.text('0:34'), findsOneWidget);
      expect(
        find.text(part == null ? 'Seek bar only' : 'Lyrics only'),
        findsNothing,
      );

      final seek = h.container.read(seekStyleChoiceProvider);
      await tester.tap(find.text(only));
      await tester.pump();
      expect(
        h.container.read(seekStyleChoiceProvider),
        part == null ? seek : SkinSeekStyle(_id),
      );
      expect(
        h.container.read(lyricsStyleChoiceProvider),
        part == null ? SkinLyricsStyle(_id) : lyrics,
      );
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 10));
    });
  }

  for (final part in const ['lyrics', 'seekbar']) {
    testWidgets('the export of a set opened from the $part holds the pictures '
        'of both parts', (tester) async {
      final picker = _Exports();
      await pumpSkinPreview(
        tester,
        SkinStoreFixture(items: [_item(set: true)]),
        target: InstalledSkinPreviewTarget(_id, part: part),
        extraOverrides: [
          documentPickerProvider.overrideWithValue(picker),
          documentPickerSupportedProvider.overrideWithValue(true),
        ],
      );
      final button = find.widgetWithText(
        OutlinedButton,
        'Export preview images',
      );
      await pumpUntil(
        tester,
        () =>
            button.evaluate().isNotEmpty &&
            tester.widget<OutlinedButton>(button).onPressed != null,
        what: 'export enabled',
      );
      await tester.ensureVisible(button);
      await tester.pump();
      await tester.tap(button);
      await pumpUntil(tester, () => picker.zip != null, what: 'the export');
      expect(ZipDecoder().decodeBytes(picker.zip!).map((e) => e.name).toSet(), {
        for (final kind in ['lyrics', 'seekbar'])
          for (final theme in ['light', 'dark'])
            skinPreviewZipPath(kind, theme),
      });
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 10));
    });
  }

  testWidgets('a set whose seek bar cannot be read exports nothing', (
    tester,
  ) async {
    final h = await pumpSkinPreview(
      tester,
      SkinStoreFixture(items: [_item(set: true)]),
      target: InstalledSkinPreviewTarget(_id, part: 'lyrics'),
      extraOverrides: [documentPickerSupportedProvider.overrideWithValue(true)],
    );
    final button = find.widgetWithText(OutlinedButton, 'Export preview images');
    VoidCallback? export() => tester.widget<OutlinedButton>(button).onPressed;
    await pumpUntil(
      tester,
      () => button.evaluate().isNotEmpty && export() != null,
      what: 'export enabled',
    );
    final styles = h.container.read(installedSkinSeekStylesProvider).value!;
    h.container
        .read(skinDecodeFailuresProvider.notifier)
        .markFailed(styles.byId[_id]!);
    await tester.pump();
    await tester.pump();
    expect(export(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('a skin with only a seek bar shows no lyrics', (tester) async {
    final neon = skinStoreItemOf(
      2,
      id: 'neon',
      name: 'Neon',
      state: SkinStoreItemState.installed,
    );
    await pumpSkinPreview(
      tester,
      SkinStoreFixture(items: [neon]),
      target: InstalledSkinPreviewTarget(neon.installId, part: 'seekbar'),
    );
    expect(find.byType(SkinPreviewStage), findsOneWidget);
    expect(find.byType(SyncedLyricsView), findsNothing);
    expect(find.text('Translated'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a set plays its lyrics over its seek bar on one clock, with '
      'the player buttons', (tester) async {
    await pumpSkinPreview(
      tester,
      SkinStoreFixture(items: [_item(set: true)]),
      target: InstalledSkinPreviewTarget(_id, part: 'lyrics'),
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(PreviewSeekBar), findsOneWidget);
    expect(find.byType(CoverTintBackground), findsOneWidget);
    expect(find.text('0:34'), findsOneWidget);

    await tester.tap(find.byTooltip('Pause'));
    await tester.pump();
    await tester.tap(find.text('And every car that passes through'));
    await tester.pump();
    expect(find.text('0:08'), findsOneWidget);
    // Paused, the clock stands.
    for (var i = 0; i < 100; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.text('0:08'), findsOneWidget);

    List<Color>? ground() => tester
        .widget<CoverTintBackground>(find.byType(CoverTintBackground))
        .palette;
    final first = ground();
    await tester.tap(find.byIcon(KIcons.skipNext));
    await tester.pump();
    expect(ground(), isNot(first));
    await tester.tap(find.byIcon(KIcons.skipPrevious));
    await tester.pump();
    expect(ground(), first);

    await tester.tap(find.byTooltip('Play'));
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.text('0:08'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  Finder playButton() =>
      find.widgetWithIcon(IconButton, KIcons.pause).hitTestable();

  for (final scale in [1.0, 2.0]) {
    testWidgets('on a short screen at text scale $scale the whole play button '
        'shows', (tester) async {
      await pumpSkinPreview(
        tester,
        SkinStoreFixture(items: [_item(set: true)]),
        target: InstalledSkinPreviewTarget(_id, part: 'lyrics'),
        size: const Size(393, 660),
        textScale: scale,
      );
      final stage = tester.getRect(find.byType(SkinPreviewStageArea));
      final play = tester.getRect(playButton());
      expect(play.height, 56);
      expect(play.top, greaterThanOrEqualTo(stage.top));
      expect(play.bottom, lessThanOrEqualTo(stage.bottom));
      await tester.pumpWidget(const SizedBox());
    });
  }

  for (final size in const [Size(412, 915), Size(800, 390)]) {
    for (final inset in [24.0, 34.0, 48.0]) {
      testWidgets('at $size the play button stays over a system bar of $inset '
          'where the stage reaches it', (tester) async {
        await pumpSkinPreview(
          tester,
          SkinStoreFixture(items: [_item(set: true)]),
          target: InstalledSkinPreviewTarget(_id, part: 'lyrics'),
          size: size,
        );
        tester.view.padding = FakeViewPadding(
          bottom: inset * tester.view.devicePixelRatio,
        );
        addTearDown(tester.view.resetPadding);
        await tester.pump();
        // Stacked, the panel is what reaches the bar.
        if (size.width < size.height) {
          await tester.tap(find.byIcon(KIcons.openFull));
          await tester.pump();
        }
        expect(
          tester.getRect(playButton()).bottom,
          lessThanOrEqualTo(size.height - inset),
        );
        await tester.pumpWidget(const SizedBox());
      });
    }
  }

  testWidgets('on a wide window the seek bar of a set stays narrow and '
      'centred', (tester) async {
    await pumpSkinPreview(
      tester,
      SkinStoreFixture(items: [_item(set: true)]),
      target: InstalledSkinPreviewTarget(_id, part: 'lyrics'),
      size: const Size(1300, 800),
    );
    final stage = tester.getRect(find.byType(SkinPreviewStageArea));
    final bar = tester.getRect(find.byType(PreviewSeekBar));
    expect(stage.width, greaterThan(700));
    expect(bar.width, lessThanOrEqualTo(560));
    expect(bar.center.dx, moreOrLessEquals(stage.center.dx, epsilon: 1));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a scene whose pictures cannot be decoded says so instead of '
      'playing', (tester) async {
    final item = _item(
      lyrics:
          '{"kind":"list","scene":{"rest":"assets/r.png",'
          '"played":"assets/p.png","tileHeight":360}}',
    );
    final h = await pumpSkinPreview(
      tester,
      SkinStoreFixture(items: [item]),
      target: InstalledSkinPreviewTarget(_id, part: 'lyrics'),
      extraOverrides: [
        installedLyricsSkinsSourceProvider.overrideWithBuild(
          (ref, _) => AsyncData([
            InstalledLyricsSkinRecord(
              installId: _id,
              name: 'Letters',
              spec: item.installed!.manifest!.specOf<LyricsSpec>(),
              scene: LyricsSceneFiles('gone', (_) async => null),
              readPreview: null,
              previewLight: null,
              previewDark: null,
              hasUpdate: false,
            ),
          ]),
        ),
      ],
    );
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(h.container.read(lyricsSceneFailuresProvider), {'gone'});
    expect(find.byType(SyncedLyricsView), findsNothing);
    expect(find.byIcon(KIcons.errorCircle), findsOneWidget);
    final use = find.widgetWithText(FilledButton, 'Use');
    expect(tester.widget<FilledButton>(use).onPressed, isNull);
    await tester.pumpWidget(const SizedBox());
  });

  /// A file picked for install that holds [item]'s package without its files.
  Future<SettingsHarness> openFile(
    WidgetTester tester,
    SkinStoreItem item, {
    MemorySettingsStore? store,
    Map<String, Uint8List> assets = const {},
  }) async {
    final held = sampleHeldSkin(
      installId: _id,
      package: SkinPackage(
        manifestBytes: Uint8List(0),
        manifestText: '{}',
        manifest: item.installed!.manifest!,
        assets: assets,
        previews: const {},
        warnings: SkinWarnings.empty,
        sha256: 'a' * 64,
        size: 1,
      ),
      source: const FileSkinSource('letters.zip'),
    );
    final fixture = SkinStoreFixture();
    fixture.skinOps.onPrepareFile = (_) async => Ok(held);
    fixture.skinOps.onInstall = (_) async =>
        SkinInstalled(_id, InstallOutcome.installed);
    final h = await pumpSkinPreview(
      tester,
      fixture,
      target: const FileSkinPreviewTarget(
        PickedDocument(handle: 'h', name: 'letters.zip'),
      ),
      store: store,
    );
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    return h;
  }

  for (final set in [false, true]) {
    testWidgets('a picked scene ${set ? 'set' : 'skin'} whose pictures cannot '
        'be decoded cannot be installed', (tester) async {
      await openFile(
        tester,
        _item(
          set: set,
          lyrics:
              '{"kind":"list","scene":{"rest":"assets/r.png",'
              '"played":"assets/p.png","tileHeight":360}}',
        ),
      );
      expect(find.byIcon(KIcons.errorCircle), findsOneWidget);
      final buttons = tester.widgetList<FilledButton>(
        find.byType(FilledButton),
      );
      expect(buttons.length, set ? 2 : 1);
      expect(buttons.map((b) => b.onPressed), everyElement(isNull));
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('installing a set again, its lyrics already chosen, tells of the '
      'whole set', (tester) async {
    final h = await openFile(tester, _item(set: true));
    await h.container
        .read(lyricsStyleChoiceProvider.notifier)
        .set(SkinLyricsStyle(_id));
    await tester.pump();
    await tester.tap(find.text('Install and use the set'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 750));
    expect(find.text('Using the whole “Letters” set.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('a lyrics skin with its files gone cannot be used, and the '
      'chosen one still says it is in use', (tester) async {
    final h = await pumpSkinPreview(
      tester,
      SkinStoreFixture(
        items: [_item(unreadable: SkinUnreadableReason.packageMissing)],
      ),
      target: InstalledSkinPreviewTarget(_id, part: 'lyrics'),
    );
    expect(find.byType(SyncedLyricsView), findsNothing);
    final use = find.widgetWithText(FilledButton, 'Use');
    expect(tester.widget<FilledButton>(use).onPressed, isNull);

    await h.container
        .read(lyricsStyleChoiceProvider.notifier)
        .set(SkinLyricsStyle(_id));
    await tester.pump();
    expect(find.widgetWithText(FilledButton, 'In use'), findsOneWidget);
  });

  testWidgets('the pictures of a scene package hold its scene', (tester) async {
    final manifest = parseSkinManifest(
      '{"schema":1,"id":"hill","version":1,"name":"Hill","license":"CC0",'
      '"lyrics":{"kind":"list","scene":{"rest":"assets/r.png",'
      '"played":"assets/p.png","tileHeight":360}}}',
    ).fold((m) => m.manifest, (e) => throw StateError('$e'));
    await tester.runAsync(() async {
      final bytes = await _green();
      Future<Uint8List> light(LyricsSceneFiles? files) async {
        final preview = skinPartScreen('lyrics').previewOf(manifest, files)!;
        return (await preview.capture(tester.view)).light;
      }

      expect(
        await light(LyricsSceneFiles('hill', (_) async => bytes)),
        isNot(await light(null)),
      );
      // Too slow to decode: no picture without its scene.
      await expectLater(
        captureLyricsPreviewPair(
          manifest.specOf<LyricsSpec>()!,
          files: LyricsSceneFiles('hill', (_) async => bytes),
          decode: (_) async => null,
          view: tester.view,
        ),
        throwsStateError,
      );
    });
  });

  testWidgets('the picture of a bouncing skin shows the ball over the middle '
      'word of its line, a picture in its place when it brings one', (
    tester,
  ) async {
    const green = Color(0xFF00FF00);
    const night = (
      background: [0x000000],
      text: 0xFFFFFF,
      artist: null,
      function: null,
      code: null,
      comment: null,
      primary: SkinRgbColor(0xFF4FB4),
      line: null,
      pattern: null,
    );
    await tester.runAsync(() async {
      Future<Rect?> found(Uint8List png, Color colour) async {
        final codec = await ui.instantiateImageCodec(png);
        final image = (await codec.getNextFrame()).image;
        final data = (await image.toByteData())!;
        Rect? box;
        for (var at = 0; at < data.lengthInBytes; at += 4) {
          if (data.getUint32(at) !=
              (colour.toARGB32() << 8 | 0xFF) & 0xFFFFFFFF) {
            continue;
          }
          final pixel = Rect.fromLTWH(
            (at ~/ 4 % image.width).toDouble(),
            (at ~/ 4 ~/ image.width).toDouble(),
            1,
            1,
          );
          box = box?.expandToInclude(pixel) ?? pixel;
        }
        image.dispose();
        return box;
      }

      for (final picture in [null, 'assets/ball.png']) {
        final pair = await captureLyricsPreviewPair(
          LyricsSpec(
            kind: LyricsSkinKind.list,
            list: LyricsList(
              reveal: LyricsReveal.bounce,
              light: night,
              ballImage: picture,
            ),
          ),
          files: LyricsSceneFiles('ball', (_) async => null),
          decodeArt: (_, _, _) {
            final recorder = ui.PictureRecorder();
            Canvas(recorder).drawRect(
              const Rect.fromLTWH(0, 0, 48, 48),
              Paint()..color = green,
            );
            return recorder.endRecording().toImage(48, 48);
          },
          view: tester.view,
        );
        for (final png in [pair.light, pair.dark]) {
          final ball = await found(
            png,
            picture == null ? const Color(0xFFFF4FB4) : green,
          );
          // The sung line is in the middle of the 320 pixels; the ball
          // stands over its letters.
          expect(ball, isNotNull, reason: '$picture');
          expect(ball!.bottom, inInclusiveRange(100, 160), reason: '$picture');
        }
      }
    });
  });

  SkinStoreItem coded() => _item(
    lyrics:
        '{"kind":"list","reveal":"type","caret":{"image":"assets/a.png"},'
        '"pictures":["assets/b.png"]}',
  );

  testWidgets('the preview of an installed code skin is handed its files', (
    tester,
  ) async {
    final item = coded();
    await pumpSkinPreview(
      tester,
      SkinStoreFixture(items: [item]),
      target: InstalledSkinPreviewTarget(_id, part: 'lyrics'),
      extraOverrides: [
        installedLyricsSkinsSourceProvider.overrideWithBuild(
          (ref, _) => AsyncData([
            InstalledLyricsSkinRecord(
              installId: _id,
              name: 'Letters',
              // Not the manifest's own, by which the rows could find it.
              spec: null,
              scene: LyricsSceneFiles('kept', (_) async => null),
              readPreview: null,
              previewLight: null,
              previewDark: null,
              hasUpdate: false,
            ),
          ]),
        ),
      ],
    );
    await tester.pump(const Duration(milliseconds: 100));
    final scope = tester.widget<LyricsSceneScope>(
      find.byType(LyricsSceneScope),
    );
    expect(scope.files.id, 'kept');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a scene too slow to read loads in Xem thử, and is not called '
      'unreadable', (tester) async {
    final item = _item(
      lyrics:
          '{"kind":"list","scene":{"rest":"assets/r.png",'
          '"played":"assets/p.png","tileHeight":360}}',
    );
    final h = await pumpSkinPreview(
      tester,
      SkinStoreFixture(items: [item]),
      target: InstalledSkinPreviewTarget(_id, part: 'lyrics'),
      extraOverrides: [
        installedLyricsSkinsSourceProvider.overrideWithBuild(
          (ref, _) => AsyncData([
            InstalledLyricsSkinRecord(
              installId: _id,
              name: 'Letters',
              spec: null,
              scene: LyricsSceneFiles(
                'slow',
                (_) async => throw TimeoutException('read'),
              ),
              readPreview: null,
              previewLight: null,
              previewDark: null,
              hasUpdate: false,
            ),
          ]),
        ),
      ],
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byIcon(KIcons.errorCircle), findsNothing);
    expect(find.byType(LyricsSpinner), findsOneWidget);
    expect(find.byType(SyncedLyricsView), findsOneWidget);
    final use = find.widgetWithText(FilledButton, 'Use');
    expect(tester.widget<FilledButton>(use).onPressed, isNotNull);
    await tester.pumpWidget(const SizedBox());
    // The waiting try goes with its provider.
    h.container.dispose();
  });

  testWidgets('a picked code skin shows its pictures before it is installed', (
    tester,
  ) async {
    await openFile(tester, coded(), assets: {'a.png': Uint8List(1)});
    final scope = tester.widget<LyricsSceneScope>(
      find.byType(LyricsSceneScope),
    );
    await tester.runAsync(
      () async => expect(await scope.files.read('a.png'), isNotNull),
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the pictures of a code package hold its pictures', (
    tester,
  ) async {
    final manifest = coded().installed!.manifest!;
    expect(manifest.specOf<LyricsSpec>()!.list!.pictures, ['assets/b.png']);
    await tester.runAsync(() async {
      final bytes = await _green();
      Future<Uint8List> light(LyricsSceneFiles? files) async {
        final preview = skinPartScreen('lyrics').previewOf(manifest, files)!;
        return (await preview.capture(tester.view)).light;
      }

      expect(
        await light(LyricsSceneFiles('art', (_) async => bytes)),
        isNot(await light(null)),
      );
    });
  });

  testWidgets('the pictures of a code skin are decoded by the given decoder', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final asked = <String>[];
      await captureLyricsPreviewPair(
        coded().installed!.manifest!.specOf<LyricsSpec>()!,
        files: LyricsSceneFiles('art', (_) async => null),
        decodeArt: (_, request, _) async {
          asked.add(request.path);
          return createTestImage(width: 8, height: 8);
        },
        view: tester.view,
      );
      expect(asked, ['assets/a.png', 'assets/b.png']);
      await expectLater(
        captureLyricsPreviewPair(
          coded().installed!.manifest!.specOf<LyricsSpec>()!,
          files: LyricsSceneFiles('art', (_) async => null),
          decodeArt: (_, _, _) async => null,
          view: tester.view,
        ),
        throwsStateError,
      );
    });
  });

  testWidgets(
    'the picture of a code skin with end-of-line pictures shows one',
    (tester) async {
      await tester.runAsync(() async {
        for (final font in [LyricsSkinFont.sans, LyricsSkinFont.vt323]) {
          // The two differ only where the end-of-line picture is drawn.
          Future<SkinPreviewPngPair> drawnWith(Color colour) =>
              captureLyricsPreviewPair(
                LyricsSpec(
                  kind: LyricsSkinKind.list,
                  font: font,
                  list: const LyricsList(
                    reveal: LyricsReveal.type,
                    pictures: ['assets/b.png'],
                  ),
                ),
                files: LyricsSceneFiles('art', (_) async => null),
                decodeArt: (_, _, _) {
                  final recorder = ui.PictureRecorder();
                  Canvas(recorder).drawRect(
                    const Rect.fromLTWH(0, 0, 48, 48),
                    Paint()..color = colour,
                  );
                  return recorder.endRecording().toImage(48, 48);
                },
                view: tester.view,
              );
          final red = await drawnWith(const Color(0xFFFF0000));
          final none = await drawnWith(const Color(0x00000000));
          expect(red.light, isNot(none.light), reason: '$font');
          expect(red.dark, isNot(none.dark), reason: '$font');
        }
      });
    },
  );

  const dialog = LyricsSpec(
    kind: LyricsSkinKind.dialog,
    font: LyricsSkinFont.vt323,
    dialog: LyricsDialog(
      frame: (
        image: 'assets/frame.png',
        darkImage: 'assets/frame-dark.png',
        slice: 18,
        inset: 9,
        edge: DialogFrameEdge.stretch,
      ),
      mark: (image: 'assets/mark.png', bob: null, spin: false),
      scene: [
        (
          image: 'assets/sky.png',
          darkImage: 'assets/night.png',
          drift: 2,
          pixelated: false,
        ),
      ],
    ),
  );

  testWidgets('the picture of a dialog skin holds every picture it brings, '
      'of both themes', (tester) async {
    await tester.runAsync(() async {
      final files = LyricsSceneFiles('game', (_) async => null);
      final asked = <String>{};
      await captureLyricsPreviewPair(
        dialog,
        files: files,
        decodeArt: (_, request, _) async {
          asked.add(request.path);
          return _square();
        },
        view: tester.view,
      );
      expect(asked, dialog.dialog!.images);
      await expectLater(
        captureLyricsPreviewPair(
          dialog,
          files: files,
          decodeArt: (_, request, _) async =>
              request.path == 'assets/night.png' ? null : _square(),
          view: tester.view,
        ),
        throwsStateError,
      );
    });
  });

  testWidgets('the picture of a skin that marks the word being sung marks one '
      'word, a picture of another is taken without a time', (tester) async {
    for (final marks in [true, false]) {
      await tester.pumpWidget(
        Directionality(
          key: ValueKey(marks),
          textDirection: TextDirection.ltr,
          child: LyricsPreviewFrame(
            spec: LyricsSpec(
              kind: LyricsSkinKind.list,
              list: LyricsList(
                activeWord: marks
                    ? (color: null, mark: LyricsWordMark.pill, markColor: null)
                    : null,
              ),
            ),
            brightness: Brightness.light,
          ),
        ),
      );
      final sweeps = tester.widgetList<KTextSweep>(find.byType(KTextSweep));
      if (!marks) {
        expect(sweeps, isEmpty);
        continue;
      }
      final shown = sweeps.where((s) => s.position != null).single;
      final at = shown.position!.value;
      final word = shown.mark!.words.lastWhere((w) => w.start <= at);
      // The word in the middle, held long enough to be looked at.
      expect(word, same(shown.mark!.words[shown.mark!.words.length ~/ 2]));
      expect(at - word.start, const Duration(milliseconds: 200));
      expect(word.end - word.start, greaterThan(const Duration(seconds: 1)));
    }
  });

  testWidgets('the picture of a dialog skin shows a sample singer, a name and '
      'a line half typed in its font', (tester) async {
    for (final place in DialogPlace.values) {
      await tester.pumpWidget(
        Directionality(
          key: ValueKey(place),
          textDirection: TextDirection.ltr,
          child: LyricsPreviewFrame(
            spec: LyricsSpec(
              kind: LyricsSkinKind.dialog,
              font: LyricsSkinFont.vt323,
              dialog: LyricsDialog(
                portrait: (
                  place: place,
                  shape: DialogShape.square,
                  cells: 16,
                  duotone: null,
                  hard: false,
                ),
              ),
            ),
            brightness: Brightness.light,
          ),
        ),
      );
      final still = find.byType(DialogStill);
      Finder shown(Finder matching) =>
          find.descendant(of: still, matching: matching);
      expect(shown(find.text('Mira Vale')), findsOneWidget);
      // One slice of the scene: two laid over each other look broken.
      expect(shown(find.byType(DialogSkinScene)), findsOneWidget);
      expect(shown(find.byType(DialogPortraitFrame)), findsOneWidget);
      final frame = tester.widget<DialogPortraitFrame>(
        find.byType(DialogPortraitFrame),
      );
      expect(frame.stands, place == DialogPlace.stand);
      final words = tester.widget<Text>(shown(find.textContaining('Say my')));
      expect(words.data, 'Say my name before');
      expect(words.style!.fontFamily, lyricsSkinFamily(LyricsSkinFont.vt323));
      expect(shown(find.byKey(dialogMarkKey)), findsNothing);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('the picture of a dialog skin holds one slice of its scene, '
      'its sliding layers moved along', (tester) async {
    await tester.runAsync(() async {
      // A tile red above and blue below, with a green post near its left.
      final recorder = ui.PictureRecorder();
      Canvas(recorder)
        ..drawRect(
          const Rect.fromLTWH(0, 0, 480, 316),
          Paint()..color = const Color(0xFFFF0000),
        )
        ..drawRect(
          const Rect.fromLTWH(0, 316, 480, 204),
          Paint()..color = const Color(0xFF0000FF),
        )
        ..drawRect(
          const Rect.fromLTWH(30, 316, 6, 204),
          Paint()..color = const Color(0xFF00FF00),
        );
      final tile = await recorder.endRecording().toImage(480, 520);
      final pair = await captureLyricsPreviewPair(
        dialog,
        files: LyricsSceneFiles('two', (_) async => null),
        decodeArt: (_, request, _) async =>
            request.path == 'assets/sky.png' ||
                request.path == 'assets/night.png'
            ? tile.clone()
            : _square(),
        view: tester.view,
      );
      tile.dispose();
      final codec = await ui.instantiateImageCodec(pair.light);
      final image = (await codec.getNextFrame()).image;
      final rgba = (await image.toByteData())!;
      List<int> at(int x, int y) => [
        for (var c = 0; c < 3; c++)
          rgba.getUint8((y * image.width + x) * 4 + c),
      ];
      expect(at(4, 20), [255, 0, 0]);
      expect(at(4, 100), [0, 255, 0]);
      expect(at(796, 100), [0, 0, 255]);
      image.dispose();
      codec.dispose();
    });
  });

  testWidgets('the picture of a list skin stands its words where the skin '
      'asks', (tester) async {
    await tester.runAsync(() async {
      Future<Uint8List> light(LyricsSkinAlign? align) async =>
          (await captureLyricsPreviewPair(
            LyricsSpec(
              kind: LyricsSkinKind.list,
              align: align,
              list: const LyricsList(),
            ),
            view: tester.view,
          )).light;

      expect(await light(LyricsSkinAlign.center), isNot(await light(null)));
    });
  });

  testWidgets('both kinds draw their 800 x 320 pictures', (tester) async {
    await tester.runAsync(() async {
      for (final kind in [LyricsSkinKind.chat, LyricsSkinKind.route]) {
        final pair = await captureLyricsPreviewPair(
          LyricsSpec(
            kind: kind,
            primary: const SkinRgbColor(0x2b4c8c),
            font: LyricsSkinFont.serif,
          ),
          view: tester.view,
        );
        for (final png in [pair.light, pair.dark]) {
          // IHDR: width and height, big endian.
          expect(png.sublist(16, 24), [0, 0, 3, 32, 0, 0, 1, 64]);
        }
      }
    });
  });
}
