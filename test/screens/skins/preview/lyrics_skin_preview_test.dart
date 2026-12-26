import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/domain/lyrics_style_choice.dart';
import 'package:hilody/src/lyrics/state/lyrics_settings.dart';
import 'package:hilody/src/lyrics/ui/lyrics_line.dart';
import 'package:hilody/src/lyrics/ui/synced_lyrics_view.dart';
import 'package:hilody/src/playback/state/playback_position_provider.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/playback/state/seek_bar_style_provider.dart';
import 'package:hilody/src/plugins/domain/package/lyrics_spec.dart';
import 'package:hilody/src/plugins/domain/package/seekbar_spec.dart';
import 'package:hilody/src/plugins/domain/skins/skin_manifest_parser.dart';
import 'package:hilody/src/plugins/domain/skins/skin_store_models.dart';
import 'package:hilody/src/screens/skins/preview/lyrics_preview_frame.dart';
import 'package:hilody/src/screens/skins/preview/skin_preview_stage.dart';
import 'package:hilody/src/screens/skins/preview/skin_preview_target.dart';
import 'package:material_ui/material_ui.dart';

import '../../../plugins/fixtures/lyrics_parts.dart';
import '../support/skin_store_fixtures.dart';

final _id = skinInstallIdOf(7);

SkinStoreItem _item({SkinUnreadableReason? unreadable}) {
  final manifest = parseSkinManifest(
    '{"schema":1,"id":"letters","version":1,"name":"Letters",'
    '"license":"CC0","lyrics":{"kind":"chat"}}',
  ).fold((m) => m.manifest, (e) => throw StateError('$e'));
  return SkinStoreItem(
    installId: _id,
    id: 'letters',
    name: 'Letters',
    author: '',
    description: '',
    version: 1,
    parts: const ['lyrics'],
    state: SkinStoreItemState.installed,
    installed: InstalledSkinView(
      installId: _id,
      id: 'letters',
      version: 1,
      parts: const ['lyrics'],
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

void main() {
  testWidgets('a lyrics-only skin runs on a sample song of its own, then Use '
      'chooses it', (tester) async {
    showLyricsPart();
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
    await tester.pump();
    await tester.pump(const Duration(seconds: 5));
    await tester.pump(const Duration(milliseconds: 100));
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

  testWidgets('a lyrics skin with its files gone cannot be used, and the '
      'chosen one still says it is in use', (tester) async {
    showLyricsPart();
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
