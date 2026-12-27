import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/domain/now_playing.dart';
import 'package:hilody/src/playback/domain/seek_bar_style.dart';
import 'package:hilody/src/playback/domain/seek_style_choice.dart';
import 'package:hilody/src/playback/domain/skin_seek_style.dart';
import 'package:hilody/src/playback/domain/waveform.dart';
import 'package:hilody/src/playback/state/installed_skin_seek_styles_provider.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/playback/state/player_ready.dart';
import 'package:hilody/src/playback/state/seek_bar_style_provider.dart';
import 'package:hilody/src/playback/state/seek_skin_providers.dart';
import 'package:hilody/src/playback/state/seek_skin_random_provider.dart';
import 'package:hilody/src/playback/state/waveform_providers.dart';
import 'package:hilody/src/plugins/domain/package/seekbar_spec.dart';
import 'package:hilody/src/plugins/domain/skins/skin_limits.dart';
import 'package:hilody/src/plugins/domain/skins/skin_store_models.dart';
import 'package:hilody/src/screens/settings/settings_routes.dart';
import 'package:hilody/src/screens/settings/ui/appearance/seek_bar_preview_card.dart';
import 'package:hilody/src/screens/settings/ui/appearance/seek_bar_skin_actions.dart';
import 'package:hilody/src/screens/settings/ui/appearance/seek_bar_skin_preview_tile.dart';
import 'package:hilody/src/screens/settings/ui/appearance/seek_bar_skin_retry.dart';
import 'package:hilody/src/screens/settings/ui/appearance/seek_bar_skins_page.dart';
import 'package:hilody/src/screens/skins/skin_paths.dart';
import 'package:hilody/src/screens/skins/store/skin_store_page.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart'
    show
        AlertDialog,
        AspectRatio,
        Brightness,
        FilledButton,
        Icon,
        Image,
        Scrollable,
        ScrollableState,
        SnackBar,
        TextButton;

import '../../playback/support/fake_skin_codec.dart';
import '../../plugins/fixtures/image_bytes.dart';
import '../../support/async_settle.dart';
import '../../support/icon_button_finders.dart';
import '../../support/memory_settings_store.dart';
import '../skins/support/skin_store_fixtures.dart';
import 'support/settings_host.dart';

String _skinId(int n) => 'skin-${n.toRadixString(16).padLeft(32, '0')}';

Future<Uint8List> _pngOf(int width, int height) async {
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawRect(
    ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    ui.Paint()..color = const ui.Color(0xFF00AA00),
  );
  final image = await recorder.endRecording().toImage(width, height);
  try {
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    return data!.buffer.asUint8List();
  } finally {
    image.dispose();
  }
}

Future<Uint8List> _validPng() => _pngOf(2, 2);

Future<ui.Image> _decodeImage(WidgetTester tester, Finder imageFinder) async {
  RawImage raw() => tester.widget<RawImage>(
    find.descendant(of: imageFinder, matching: find.byType(RawImage)),
  );
  await pumpUntil(tester, () => raw().image != null, what: 'image decode');
  return raw().image!;
}

class _FakeInstalledSkins extends InstalledSkinSeekStylesNotifier {
  _FakeInstalledSkins(this._initial);

  final AsyncValue<InstalledSkinSeekStyles> _initial;

  @override
  AsyncValue<InstalledSkinSeekStyles> build() => _initial;

  void emit(Iterable<InstalledSkinSeekStyle> styles) =>
      state = AsyncData(InstalledSkinSeekStyles(styles));

  void emitLoading() => state = const AsyncLoading();

  void emitError(Object error) => state = AsyncError(error, StackTrace.current);

  Override get asOverride =>
      installedSkinSeekStylesProvider.overrideWith(() => this);
}

class _ThrowingStore extends MemorySettingsStore {
  bool failWrites = false;
  Set<String> failKeys = const {};
  int writeCount = 0;

  @override
  Future<void> write(String key, Object? value) {
    writeCount++;
    if (failWrites || failKeys.contains(key)) {
      return Future.error(StateError('write failed for $key'));
    }
    return super.write(key, value);
  }
}

InstalledSkinSeekStyle _skin(
  int n, {
  required String name,
  String? author = 'hilody',
  String description = '',
  SeekbarTrack track = const WaveTrack(kind: WaveKind.bars),
  SkinColor? primary,
  SkinColor? secondary,
  UnreadableReason? unreadable,
  bool noSpec = false,
  String? previewLight = 'seekbar-light.png',
  String? previewDark = 'seekbar-dark.png',
  SkinAssetReader? readAsset,
  bool hasUpdate = false,
}) => InstalledSkinSeekStyle(
  installId: _skinId(n),
  name: name,
  version: 1,
  sha256: n.toRadixString(16).padLeft(64, 'a'),
  revision: 1,
  author: author,
  description: description,
  spec: noSpec
      ? null
      : SeekbarSpec(track: track, primary: primary, secondary: secondary),
  unreadable: unreadable,
  previewLight: previewLight,
  previewDark: previewDark,
  readAsset: readAsset,
  hasUpdate: hasUpdate,
);

Finder _selectedCard(String label) => find.byWidgetPredicate(
  (w) =>
      w is Semantics &&
      // "{name}, {place} of {count}"
      (w.properties.label?.startsWith('$label, ') ?? false) &&
      w.properties.selected == true,
  description: 'selected "$label"',
);

Finder _cardByTitle(String title) => find.byWidgetPredicate(
  (w) => w is KSeekStyleCard && w.title == title,
  description: 'card "$title"',
);

Future<void> _tapCard(WidgetTester tester, String title) async {
  await tester.ensureVisible(_cardByTitle(title));
  await tester.pump();
  await tester.tap(_cardByTitle(title));
}

Future<void> _longPressCard(WidgetTester tester, String title) async {
  await tester.ensureVisible(_cardByTitle(title));
  await tester.pump();
  await tester.longPress(_cardByTitle(title));
}

/// The store button of the row's heading.
final _store = find.byWidgetPredicate(
  (w) => w is KIconButton && w.tooltip == 'Store',
  description: 'the Store button',
);

/// The retry button in the dialog of an unreadable skin.
final _retry = find.descendant(
  of: find.byType(AlertDialog),
  matching: find.widgetWithText(FilledButton, 'Try again'),
);

/// Brings [target] to the middle: the held preview covers what is scrolled
/// right under the top edge.
Future<void> _middle(WidgetTester tester, Finder target) async {
  await Scrollable.ensureVisible(tester.element(target), alignment: 0.5);
  await tester.pumpAndSettle();
}

final _head = find.byType(KDisclosureHead);

/// Whether the Tuỳ chỉnh block is open.
bool _open(WidgetTester tester) => tester.widget<KDisclosureHead>(_head).open;

void main() {
  late Uint8List png;
  late Uint8List widePng;
  late Uint8List extraWidePng;
  late Uint8List tallPng;
  late Uint8List smallPng;

  setUpAll(() async {
    png = await _validPng();
    widePng = await _pngOf(800, 320);
    extraWidePng = await _pngOf(2000, 250);
    tallPng = await _pngOf(800, 1200);
    smallPng = await _pngOf(120, 48);
  });

  Future<Uint8List?> validReader(String name) async => png;

  group('unified grid and layout', () {
    testWidgets(
      'one grid with all 7 built-ins + more than 6 skins, no cap, Store button on the heading',
      (tester) async {
        final skins = [
          for (var i = 1; i <= 8; i++)
            _skin(
              i,
              name: 'Skin 0$i',
              description: 'Desc 0$i',
              readAsset: validReader,
            ),
        ];
        var storeOpened = 0;
        await pumpSettings(
          tester,
          location: SettingsPaths.seekBar,
          size: const Size(400, 1800),
          reduceMotion: true,
          scaffold: true,
          overrides: [
            _FakeInstalledSkins(AsyncData(InstalledSkinSeekStyles(skins)))
                .asOverride,
            seekBarSkinActionsProvider.overrideWithValue(
              SeekBarSkinActions(onOpenStore: (_) => storeOpened++),
            ),
          ],
        );

        // One row holding 7 built-ins + 8 skins = 15 cards.
        expect(find.byType(KPreviewStrip<SeekStyleChoice?>), findsOneWidget);
        expect(find.byType(KSeekStyleCard), findsNWidgets(15));
        expect(find.text('Built-in'), findsNothing);
        expect(find.text('From plugins'), findsNothing);
        expect(find.textContaining('All styles from plugins'), findsNothing);

        // The Store icon button sits on the heading.
        expect(_store, findsOneWidget);
        await tester.tap(_store);
        await tester.pump();
        expect(storeOpened, 1);

        // With skins installed, no dashed "+ Add" card.
        expect(find.text('Add'), findsNothing);
        expect(find.bySemanticsLabel('Add skins from the store'), findsNothing);

        // Built-ins come first, then all 8 skins sorted by name.
        final titles = [
          for (final c in tester.widgetList<KSeekStyleCard>(
            find.byType(KSeekStyleCard),
          ))
            c.title,
        ];
        expect(titles.take(7), [
          'Bars',
          'Dots',
          'Line',
          'Mirror',
          'Squiggle',
          'Strands',
          'Flat bar',
        ]);
        expect(titles.skip(7), [for (var i = 1; i <= 8; i++) 'Skin 0$i']);

        // No radio buttons anywhere; Bars selected with check mark.
        expect(
          find.bySemanticsLabel(RegExp('radio', caseSensitive: false)),
          findsNothing,
        );
        expect(_selectedCard('Bars'), findsOneWidget);
      },
    );

    testWidgets(
      'no skins installed shows dashed "+ Add" card that opens store; hidden when loading',
      (tester) async {
        var storeOpened = 0;
        final fake = _FakeInstalledSkins(const AsyncLoading());
        await pumpSettings(
          tester,
          location: SettingsPaths.seekBar,
          size: const Size(400, 1400),
          reduceMotion: true,
          scaffold: true,
          overrides: [
            fake.asOverride,
            seekBarSkinActionsProvider.overrideWithValue(
              SeekBarSkinActions(onOpenStore: (_) => storeOpened++),
            ),
          ],
        );

        // Loading: do not flash "+ Add".
        expect(find.text('Add'), findsNothing);

        // Settled empty: dashed "+ Add" tile appears.
        fake.emit(const []);
        await tester.pumpAndSettle();
        expect(find.text('Add'), findsOneWidget);
        final addCard = find.bySemanticsLabel('Add skins from the store');
        expect(addCard, findsOneWidget);
        final addSize = tester.getSize(addCard);
        expect(addSize.height, greaterThanOrEqualTo(48));

        await tester.ensureVisible(find.text('Add'));
        await tester.pump();
        await tester.tap(find.text('Add'));
        await tester.pump();
        expect(storeOpened, 1);

        // Once a skin is installed, "+ Add" disappears.
        fake.emit([_skin(1, name: 'Neon', readAsset: validReader)]);
        await tester.pumpAndSettle();
        expect(find.text('Add'), findsNothing);
        expect(addCard, findsNothing);
      },
    );

    int firstRowCount(WidgetTester tester) {
      final cards = find.byType(KSeekStyleCard);
      final firstY = tester.getTopLeft(cards.first).dy;
      var count = 0;
      for (var i = 0; i < cards.evaluate().length; i++) {
        if ((tester.getTopLeft(cards.at(i)).dy - firstY).abs() < 1) {
          count++;
        }
      }
      return count;
    }

    testWidgets('all styles: mobile uses 2 columns', (tester) async {
      await pumpSettings(
        tester,
        location: SettingsPaths.seekBarAll,
        size: const Size(400, 1400),
        reduceMotion: true,
        scaffold: true,
        overrides: [
          _FakeInstalledSkins(
            AsyncData(
              InstalledSkinSeekStyles([
                _skin(1, name: 'Neon', readAsset: validReader),
              ]),
            ),
          ).asOverride,
        ],
      );
      expect(firstRowCount(tester), 2);
    });

    testWidgets('all styles: desktop uses 3 columns inside 760 width', (
      tester,
    ) async {
      await pumpSettings(
        tester,
        location: SettingsPaths.seekBarAll,
        size: const Size(1400, 1000),
        reduceMotion: true,
        scaffold: true,
        overrides: [
          _FakeInstalledSkins(
            AsyncData(
              InstalledSkinSeekStyles([
                _skin(1, name: 'Neon', readAsset: validReader),
              ]),
            ),
          ).asOverride,
        ],
      );
      expect(firstRowCount(tester), 3);
      expect(
        tester.getSize(find.byType(PageHeader)).width,
        KLayout.settingsWide - 2 * KLayout.gutterDesktop,
      );
    });

    testWidgets('all styles: 200% text scale stacks cards in 1 column', (
      tester,
    ) async {
      await pumpSettings(
        tester,
        location: SettingsPaths.seekBarAll,
        size: const Size(400, 1600),
        textScale: 2,
        reduceMotion: true,
        scaffold: true,
        overrides: [
          _FakeInstalledSkins(
            AsyncData(
              InstalledSkinSeekStyles([
                _skin(1, name: 'Neon', readAsset: validReader),
              ]),
            ),
          ).asOverride,
        ],
      );
      expect(firstRowCount(tester), 1);
    });
  });

  group('second-line states and semantics', () {
    testWidgets(
      'second line shows only for Update available and Cannot be read (package & decode failure); never Showing on this track on built-in or fallback skin',
      (tester) async {
        final semantics = tester.ensureSemantics();
        final sUpdate = _skin(
          1,
          name: 'Vinyl',
          hasUpdate: true,
          readAsset: validReader,
        );
        final sBrokenPkg = _skin(
          2,
          name: 'BrokenPkg',
          unreadable: UnreadableReason.broken,
          noSpec: true,
          hasUpdate: true,
        );
        final sDecodeFail = _skin(
          3,
          name: 'FailDecode',
          readAsset: validReader,
        );
        final sPlain = _skin(4, name: 'Neon', readAsset: validReader);
        final sStar = _skin(
          5,
          name: 'Snail',
          track: const FlatTrack(),
          readAsset: validReader,
        );
        final store = MemorySettingsStore();
        await store.write('playback.seek_bar_fallback', 'skin:${_skinId(5)}');

        final h = await pumpSettings(
          tester,
          location: SettingsPaths.seekBar,
          size: const Size(1400, 1600),
          reduceMotion: true,
          scaffold: true,
          store: store,
          overrides: [
            _FakeInstalledSkins(
              AsyncData(
                InstalledSkinSeekStyles([
                  sUpdate,
                  sBrokenPkg,
                  sDecodeFail,
                  sPlain,
                  sStar,
                ]),
              ),
            ).asOverride,
            playerCreatedProvider.overrideWithValue(true),
            nowPlayingProvider.overrideWith(
              (ref) => Stream.value(const NowPlaying(entryId: 9)),
            ),
            waveformProvider.overrideWith(
              (ref) => Stream.value(
                const WaveformView(entryId: 9, status: WaveformStatus.none),
              ),
            ),
          ],
        );

        // Record runtime decode failure for sDecodeFail.
        h.container
            .read(skinDecodeFailuresProvider.notifier)
            .markFailed(sDecodeFail);
        await tester.pumpAndSettle();

        KSeekStyleCard card(String title) =>
            tester.widget<KSeekStyleCard>(_cardByTitle(title));

        expect(card('Bars').status, isNull);
        expect(card('Bars').caption, isNull);
        expect(card('Flat bar').status, isNull);
        expect(card('Neon').status, isNull);
        expect(card('Neon').caption, isNull);
        expect(card('Vinyl').status, 'Update available');
        // Random is off, so ★ fallback never shows "Showing on this track"
        // (it appears only on the active skin card while random is on).
        expect(card('Snail').status, isNull);
        expect(card('Snail').fallback, isTrue);
        expect(find.text('Showing on this track'), findsNothing);
        expect(card('BrokenPkg').status, 'Cannot be read');
        expect(card('BrokenPkg').unreadable, isTrue);
        expect(card('FailDecode').status, 'Cannot be read');
        expect(card('FailDecode').unreadable, isTrue);

        // Semantics expose name + state + selected.
        expect(
          tester.getSemantics(_cardByTitle('Bars')).label,
          'Bars, 1 of 12',
        );
        expect(
          tester.getSemantics(_cardByTitle('Bars')).hint,
          contains('Bars, in use. Tap to customise'),
        );
        expect(
          tester.getSemantics(_cardByTitle('Vinyl')).label,
          startsWith('Vinyl, '),
        );
        expect(
          tester.getSemantics(_cardByTitle('Vinyl')).hint,
          contains('Update available'),
        );
        expect(
          tester.getSemantics(_cardByTitle('Snail')).hint,
          allOf(
            contains('Fallback style'),
            isNot(contains('Showing on this track')),
          ),
        );
        expect(
          tester.getSemantics(_cardByTitle('FailDecode')).hint,
          contains('Cannot be read'),
        );

        semantics.dispose();
      },
    );
  });

  group('selection, SnackBar undo, description and sheets', () {
    testWidgets(
      'tap writes skin:<installId> + shows SnackBar + Undo restores previous; description under grid follows style in use',
      (tester) async {
        final neon = _skin(
          1,
          name: 'Neon',
          description: 'Glowing neon bars.',
          readAsset: validReader,
        );
        final h = await pumpSettings(
          tester,
          location: SettingsPaths.seekBar,
          size: const Size(400, 1400),
          reduceMotion: true,
          scaffold: true,
          overrides: [
            _FakeInstalledSkins(AsyncData(InstalledSkinSeekStyles([neon])))
                .asOverride,
          ],
        );

        // Default: Bars description under grid; random switch sits below it,
        // disabled with only 1 installed skin.
        expect(
          find.text("Vertical bars drawn from the track's waveform."),
          findsOneWidget,
        );
        expect(find.text('Random skin per track'), findsOneWidget);
        expect(find.text('Needs at least 2 installed skins.'), findsOneWidget);

        // Tap Neon -> writes skin:<id>, shows SnackBar, updates description.
        await _tapCard(tester, 'Neon');
        await tester.pumpAndSettle();

        expect(h.store.read('playback.seek_bar_style'), 'skin:${_skinId(1)}');
        expect(_selectedCard('Neon'), findsOneWidget);
        expect(find.text('Using Neon.'), findsOneWidget);
        expect(find.text('Undo'), findsOneWidget);
        expect(find.text('Glowing neon bars.'), findsOneWidget);

        // Tap Undo -> restores Bars.
        await tester.tap(find.text('Undo'));
        await tester.pumpAndSettle();

        expect(h.store.read('playback.seek_bar_style'), 'bars');
        expect(_selectedCard('Bars'), findsOneWidget);
        expect(
          find.text("Vertical bars drawn from the track's waveform."),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'long-press on another skin uses it and opens its options with remove; a tap on the one in use opens them too',
      (tester) async {
        final neon = _skin(
          1,
          name: 'Neon',
          author: 'hilody',
          description: 'Glowing neon bars.',
          primary: const SkinRgbColor(0xFF4FD8),
          readAsset: validReader,
        );
        String? removedId;
        final h = await pumpSettings(
          tester,
          location: SettingsPaths.seekBar,
          size: const Size(400, 1400),
          reduceMotion: true,
          scaffold: true,
          overrides: [
            _FakeInstalledSkins(AsyncData(InstalledSkinSeekStyles([neon])))
                .asOverride,
            seekBarSkinActionsProvider.overrideWithValue(
              SeekBarSkinActions(onRemoveSkin: (_, id) => removedId = id),
            ),
          ],
        );

        // Long-press unselected Neon -> uses it and opens its options.
        await _longPressCard(tester, 'Neon');
        await tester.pumpAndSettle();
        expect(h.store.read('playback.seek_bar_style'), 'skin:${_skinId(1)}');
        expect(find.text('Using Neon.'), findsOneWidget);
        expect(_open(tester), isTrue);
        expect(find.text('Skin · based on Bars · hilody'), findsOneWidget);

        await _middle(tester, byIconButton('Remove skin Neon'));
        await tester.tap(byIconButton('Remove skin Neon'));
        await tester.pumpAndSettle();
        expect(removedId, _skinId(1));

        // Close it, then tap the skin in use: the options come back.
        await _middle(tester, _head);
        await tester.tap(_head);
        await tester.pumpAndSettle();
        expect(_open(tester), isFalse);
        await _tapCard(tester, 'Neon');
        await tester.pumpAndSettle();
        expect(_open(tester), isTrue);
      },
    );

    testWidgets(
      'unreadable skin: a tap explains in a dialog without selecting; tapping Bars replaces the broken stored skin',
      (tester) async {
        final broken = _skin(
          2,
          name: 'Cracked',
          unreadable: UnreadableReason.broken,
          noSpec: true,
        );
        final store = MemorySettingsStore();
        await store.write('playback.seek_bar_style', 'skin:${_skinId(2)}');

        await pumpSettings(
          tester,
          location: SettingsPaths.seekBar,
          size: const Size(400, 1400),
          reduceMotion: true,
          scaffold: true,
          store: store,
          overrides: [
            _FakeInstalledSkins(AsyncData(InstalledSkinSeekStyles([broken])))
                .asOverride,
          ],
        );

        // Preview notice names Cracked; Bars shows selected.
        expect(
          find.textContaining('Cracked cannot be read, so Bars is used.'),
          findsOneWidget,
        );
        expect(_selectedCard('Bars'), findsOneWidget);

        // Tap unreadable Cracked -> the dialog, nothing selected.
        await _tapCard(tester, 'Cracked');
        await tester.pumpAndSettle();
        expect(find.text('Cannot read “Cracked”'), findsOneWidget);
        expect(
          find.textContaining('skin.json or its assets cannot be read.'),
          findsOneWidget,
        );
        expect(find.textContaining('is kept'), findsOneWidget);
        expect(find.widgetWithText(TextButton, 'Remove skin'), findsOneWidget);
        // A broken package cannot be helped by reading it again.
        expect(_retry, findsNothing);
        await tester.tap(find.widgetWithText(TextButton, 'Close'));
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsNothing);
        expect(store.read('playback.seek_bar_style'), 'skin:${_skinId(2)}');

        // Tap Bars -> writes 'bars' (does not open Bars sheet), with Undo restoring Cracked.
        await _tapCard(tester, 'Bars');
        await tester.pumpAndSettle();
        expect(_open(tester), isFalse);
        expect(store.read('playback.seek_bar_style'), 'bars');
        expect(find.text('Using Bars.'), findsOneWidget);
      },
    );
  });

  group('fallback ★ picker', () {
    testWidgets(
      'lists eligible built-ins + readable flat/squiggle/strands skins only; excludes wave and unreadable skins unless stored ★',
      (tester) async {
        final waveSkin = _skin(
          1,
          name: 'Neon',
          track: const WaveTrack(kind: WaveKind.bars),
          readAsset: validReader,
        );
        final flatSkin = _skin(
          2,
          name: 'Snail',
          track: const FlatTrack(),
          readAsset: validReader,
        );
        final squigSkin = _skin(
          3,
          name: 'Ribbon',
          track: const SquigTrack(),
          readAsset: validReader,
        );
        final strandsSkin = _skin(
          4,
          name: 'Aurora',
          track: const StrandsTrack(),
          readAsset: validReader,
        );
        final brokenOther = _skin(
          5,
          name: 'DeadFlat',
          track: const FlatTrack(),
          unreadable: UnreadableReason.broken,
          noSpec: true,
        );

        final h = await pumpSettings(
          tester,
          location: SettingsPaths.seekBar,
          size: const Size(400, 1400),
          reduceMotion: true,
          scaffold: true,
          overrides: [
            _FakeInstalledSkins(
              AsyncData(
                InstalledSkinSeekStyles([
                  waveSkin,
                  flatSkin,
                  squigSkin,
                  strandsSkin,
                  brokenOther,
                ]),
              ),
            ).asOverride,
          ],
        );

        await tester.ensureVisible(find.text('While a track has no waveform'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('While a track has no waveform'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('While a track has no waveform'));
        await tester.pumpAndSettle();

        expect(find.text('Fallback style ★'), findsOneWidget);
        Finder rowWith(String name) => find.descendant(
          of: find.byType(SelectionRow),
          matching: find.text(name),
        );

        // Eligible built-ins.
        expect(rowWith('Squiggle'), findsOneWidget);
        expect(rowWith('Strands'), findsOneWidget);
        expect(rowWith('Flat bar'), findsOneWidget);

        // Eligible readable skins.
        expect(rowWith('Snail'), findsOneWidget);
        expect(rowWith('Ribbon'), findsOneWidget);
        expect(rowWith('Aurora'), findsOneWidget);

        // Excluded: wave skin & unreadable non-stored skin.
        expect(rowWith('Neon'), findsNothing);
        expect(rowWith('DeadFlat'), findsNothing);

        // Pick Snail -> writes skin:<id> to playback.seek_bar_fallback, leaves main style untouched.
        await tester.tap(rowWith('Snail'));
        await tester.pumpAndSettle();
        expect(
          h.store.read('playback.seek_bar_fallback'),
          'skin:${_skinId(2)}',
        );
        expect(h.store.read('playback.seek_bar_style'), isNull);
        expect(find.text('Use ★ Snail'), findsOneWidget);
      },
    );
  });

  group('preview image loading and missing tile', () {
    testWidgets(
      'reads light or dark preview by theme; missing, oversized or corrupt preview shows empty icon tile and card stays usable',
      (tester) async {
        final requested = <String>[];
        final good = _skin(
          1,
          name: 'Good',
          previewLight: 'light.png',
          previewDark: 'dark.png',
          readAsset: (name) async {
            requested.add(name);
            return png;
          },
        );
        final missing = _skin(
          2,
          name: 'NoPreview',
          previewLight: null,
          previewDark: null,
          readAsset: validReader,
        );
        final oversizedPng = Uint8List(maxSkinPreviewBytes + 1)..setAll(0, png);
        final oversized = _skin(
          3,
          name: 'TooBig',
          previewLight: 'big.png',
          previewDark: 'big.png',
          readAsset: (_) async => oversizedPng,
        );
        final animated = _skin(
          4,
          name: 'AnimPng',
          previewLight: 'anim.png',
          previewDark: 'anim.png',
          readAsset: (_) async => pngBytes(100, 40, animated: true),
        );

        // Light theme requests light.png.
        final h = await pumpSettings(
          tester,
          location: SettingsPaths.seekBar,
          size: const Size(1400, 1400),
          reduceMotion: true,
          scaffold: true,
          theme: buildHilodyTheme(brightness: Brightness.light),
          overrides: [
            _FakeInstalledSkins(
              AsyncData(
                InstalledSkinSeekStyles([good, missing, oversized, animated]),
              ),
            ).asOverride,
          ],
        );
        expect(requested, contains('light.png'));
        expect(requested, isNot(contains('dark.png')));

        // Good renders an Image; missing / oversized / animated render KIcons.imageOff.
        expect(
          find.descendant(
            of: _cardByTitle('Good'),
            matching: find.byType(Image),
          ),
          findsOneWidget,
        );
        for (final name in ['NoPreview', 'TooBig', 'AnimPng']) {
          expect(
            find.descendant(
              of: _cardByTitle(name),
              matching: find.byWidgetPredicate(
                (w) => w is Icon && w.icon == KIcons.imageOff,
              ),
            ),
            findsOneWidget,
          );
          expect(
            find.descendant(
              of: _cardByTitle(name),
              matching: find.byType(Image),
            ),
            findsNothing,
          );
        }

        // Card with missing preview is still usable (not decode-failed, selectable).
        expect(h.container.read(skinDecodeFailuresProvider).isEmpty, isTrue);
        await _tapCard(tester, 'NoPreview');
        await tester.pumpAndSettle();
        expect(h.store.read('playback.seek_bar_style'), 'skin:${_skinId(2)}');
        expect(find.byType(SkinSeekPreviewTile), findsNWidgets(4));
      },
    );

    testWidgets('dark theme reads previewDark instead of previewLight', (
      tester,
    ) async {
      final requested = <String>[];
      final good = _skin(
        1,
        name: 'Good',
        previewLight: 'light.png',
        previewDark: 'dark.png',
        readAsset: (name) async {
          requested.add(name);
          return png;
        },
      );
      await pumpSettings(
        tester,
        location: SettingsPaths.seekBar,
        size: const Size(1400, 1400),
        reduceMotion: true,
        scaffold: true,
        theme: buildHilodyTheme(brightness: Brightness.dark),
        overrides: [
          _FakeInstalledSkins(AsyncData(InstalledSkinSeekStyles([good])))
              .asOverride,
        ],
      );
      expect(requested, contains('dark.png'));
      expect(requested, isNot(contains('light.png')));
      expect(find.byType(SkinSeekPreviewTile), findsOneWidget);
    });

    for (final (label, pageSize, dpr) in [
      ('mobile', const Size(400, 1400), 3.0),
      ('desktop', const Size(1400, 1400), 3.0),
    ]) {
      testWidgets(
        '$label: decoded skin preview covers box on both sides (wide, tall) and skips resize when smaller',
        (tester) async {
          PaintingBinding.instance.imageCache.clear();
          addTearDown(PaintingBinding.instance.imageCache.clear);
          final skins = [
            _skin(1, name: 'Wide', readAsset: (_) async => widePng),
            _skin(2, name: 'ExtraWide', readAsset: (_) async => extraWidePng),
            _skin(3, name: 'Tall', readAsset: (_) async => tallPng),
            _skin(4, name: 'Small', readAsset: (_) async => smallPng),
          ];

          await pumpSettings(
            tester,
            location: SettingsPaths.seekBar,
            size: pageSize,
            reduceMotion: true,
            scaffold: true,
            overrides: [
              _FakeInstalledSkins(AsyncData(InstalledSkinSeekStyles(skins)))
                  .asOverride,
            ],
          );
          tester.view.devicePixelRatio = dpr;
          tester.view.physicalSize = Size(
            pageSize.width * dpr,
            pageSize.height * dpr,
          );
          await tester.pump();

          Future<({ImageProvider provider, Size box, ui.Image decoded})>
          inspect(String title) async {
            final tileFinder = find.descendant(
              of: _cardByTitle(title),
              matching: find.byType(SkinSeekPreviewTile),
            );
            final imageFinder = find.descendant(
              of: tileFinder,
              matching: find.byType(Image),
            );
            expect(imageFinder, findsOneWidget);
            final box = tester.getSize(tileFinder);
            final provider = tester.widget<Image>(imageFinder).image;
            final decoded = await _decodeImage(tester, imageFinder);
            return (provider: provider, box: box, decoded: decoded);
          }

          // Wide 5:2 (800x320): covers box on both sides, downscaled to cover.
          final wide = await inspect('Wide');
          expect(
            wide.decoded.width,
            greaterThanOrEqualTo(wide.box.width * dpr),
          );
          expect(
            wide.decoded.height,
            greaterThanOrEqualTo(wide.box.height * dpr),
          );
          expect(
            wide.decoded.width,
            lessThanOrEqualTo((wide.box.width * dpr).ceil() + 1),
          );
          expect(wide.decoded.width, lessThan(800));
          expect(wide.decoded.height, lessThan(320));

          // Extra-wide 8:1 (2000x250): height-constrained cover, downscaled.
          final extraWide = await inspect('ExtraWide');
          expect(
            extraWide.decoded.width,
            greaterThanOrEqualTo(extraWide.box.width * dpr),
          );
          expect(
            extraWide.decoded.height,
            greaterThanOrEqualTo(extraWide.box.height * dpr),
          );
          expect(
            extraWide.decoded.height,
            lessThanOrEqualTo((extraWide.box.height * dpr).ceil() + 1),
          );
          expect(extraWide.decoded.width, lessThan(2000));
          expect(extraWide.decoded.height, lessThan(250));

          // Tall (800x1200): covers box on both sides, downscaled.
          final tall = await inspect('Tall');
          expect(
            tall.decoded.width,
            greaterThanOrEqualTo(tall.box.width * dpr),
          );
          expect(
            tall.decoded.height,
            greaterThanOrEqualTo(tall.box.height * dpr),
          );
          expect(
            tall.decoded.width,
            lessThanOrEqualTo((tall.box.width * dpr).ceil() + 1),
          );
          expect(tall.decoded.width, lessThan(800));
          expect(tall.decoded.height, lessThan(1200));

          // Smaller than box (120x48): no resize, exact intrinsic dimensions.
          final small = await inspect('Small');
          expect(small.provider, isNot(isA<ResizeImage>()));
          expect(small.decoded.width, 120);
          expect(small.decoded.height, 48);
        },
      );
    }
  });

  group('skin options, reset and a11y', () {
    testWidgets(
      'skin options write to skin:<id>, reset to the skin origin with Undo, and lock what the skin fixes on one line',
      (tester) async {
        final snail = _skin(
          7,
          name: 'Snail',
          track: const FlatTrack(),
          primary: const SkinRgbColor(0x00C853),
          readAsset: validReader,
        );
        final h = await pumpSettings(
          tester,
          location: SettingsPaths.seekBar,
          size: const Size(400, 1400),
          reduceMotion: true,
          scaffold: true,
          overrides: [
            _FakeInstalledSkins(AsyncData(InstalledSkinSeekStyles([snail])))
                .asOverride,
          ],
        );

        await _longPressCard(tester, 'Snail');
        await tester.pumpAndSettle();

        final locked = find.byType(KLockedRow);
        expect(locked, findsOneWidget);
        expect(
          find.descendant(of: locked, matching: find.text("The skin's")),
          findsOneWidget,
        );
        const own =
            'The Color section at the bottom of the page does not '
            'change this skin.';
        expect(find.text(own), findsOneWidget);
        // The ★ is set by the page's own row, not from here.
        expect(find.text('Fallback style ★'), findsNothing);

        await _middle(tester, find.text('My color'));
        await tester.tap(find.text('My color'));
        await tester.pumpAndSettle();
        Object? stored() =>
            (h.store.read('playback.seek_bar_tuning')
                as Map<String, Object?>?)?['skin:${_skinId(7)}'];
        expect(stored(), {'colour': 'mine'});
        expect(find.text(own), findsNothing);
        expect(
          find.text('Follows the Color section at the bottom of the page.'),
          findsOneWidget,
        );

        await _middle(tester, _head);
        await tester.tap(byIconButton("Reset Snail to the skin's"));
        await tester.pumpAndSettle();
        expect(find.text("Snail set to the skin's."), findsOneWidget);
        expect(stored(), isNull);
        await tester.tap(find.text('Undo'));
        await tester.pumpAndSettle();
        expect(stored(), {'colour': 'mine'});
      },
    );

    testWidgets(
      'mobile a11y: Store button and cards meet 48 dp target; reduced motion shows notice',
      (tester) async {
        await pumpSettings(
          tester,
          location: SettingsPaths.seekBar,
          size: const Size(400, 1200),
          reduceMotion: true,
          scaffold: true,
          overrides: [
            _FakeInstalledSkins(AsyncData(InstalledSkinSeekStyles.empty))
                .asOverride,
            seekBarSkinActionsProvider.overrideWithValue(
              SeekBarSkinActions(onOpenStore: (_) {}),
            ),
          ],
        );
        expect(tester.getSize(_store), const Size(48, 48));
        expect(
          tester.getSize(_cardByTitle('Bars')).height,
          greaterThanOrEqualTo(48),
        );
        expect(find.textContaining('Reduce motion is on'), findsOneWidget);
        expect(byIconButton('Back'), findsOneWidget);
        expect(byIconButton('About Seek bar style'), findsOneWidget);
      },
    );

    testWidgets(
      'desktop arrow keys show one choice SnackBar replacing the previous without queueing',
      (tester) async {
        final h = await pumpSettings(
          tester,
          location: SettingsPaths.seekBar,
          size: const Size(1400, 1000),
          reduceMotion: true,
          scaffold: true,
          overrides: [
            _FakeInstalledSkins(AsyncData(InstalledSkinSeekStyles.empty))
                .asOverride,
          ],
        );

        // Focus first card (Bars), then move across 3 cards rapidly while the
        // first SnackBar is mid-entrance/exit (the real rapid-arrow case).
        final firstCard = tester.widget<KSeekStyleCard>(_cardByTitle('Bars'));
        firstCard.focusNode!.requestFocus();
        await tester.pump();

        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        // Pump to flush stale-toast skip, then let Mirror's entrance finish.
        await tester.pump();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pump();

        expect(h.store.read('playback.seek_bar_style'), 'mirror');
        expect(find.text('Using Mirror.'), findsOneWidget);
        expect(find.text('Using Dots.'), findsNothing);
        expect(find.text('Using Line.'), findsNothing);

        // Once the single SnackBar times out, no older choice SnackBar pops up.
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();
        expect(find.byType(SnackBar), findsNothing);
        expect(find.text('Using Dots.'), findsNothing);
        expect(find.text('Using Line.'), findsNothing);
      },
    );

    for (final (shell, size, target) in [
      ('mobile', const Size(400, 1200), 48.0),
      ('desktop', const Size(1400, 1000), 36.0),
    ]) {
      testWidgets('$shell: the two heading buttons are $target dp, over the '
          'row', (tester) async {
        await pumpSettings(
          tester,
          location: SettingsPaths.seekBar,
          size: size,
          reduceMotion: true,
          scaffold: true,
          overrides: [
            _FakeInstalledSkins(AsyncData(InstalledSkinSeekStyles.empty))
                .asOverride,
            seekBarSkinActionsProvider.overrideWithValue(
              SeekBarSkinActions(onOpenStore: (_) {}),
            ),
          ],
        );
        expect(tester.getSize(_store), Size(target, target));
        expect(
          tester.getBottomLeft(_store).dy,
          lessThanOrEqualTo(
            tester.getTopLeft(find.byType(KPreviewStrip<SeekStyleChoice?>)).dy,
          ),
        );
      });
    }
  });

  group('random skin per track switch and second line', () {
    testWidgets(
      'switch sits under description and above ★; disabled under 2 readable skins; enabled from 2 readable with count',
      (tester) async {
        final s1 = _skin(
          1,
          name: 'Alpha',
          description: 'Alpha desc.',
          readAsset: validReader,
        );
        final s2 = _skin(
          2,
          name: 'Beta',
          description: 'Beta desc.',
          readAsset: validReader,
        );
        final s3Broken = _skin(
          3,
          name: 'Cracked',
          unreadable: UnreadableReason.broken,
          noSpec: true,
        );
        final fake = _FakeInstalledSkins(
          AsyncData(InstalledSkinSeekStyles([s1, s3Broken])),
        );

        final h = await pumpSettings(
          tester,
          location: SettingsPaths.seekBar,
          size: const Size(400, 1800),
          reduceMotion: true,
          scaffold: true,
          overrides: [
            fake.asOverride,
            seekSkinRandomPickProvider.overrideWithValue((_) => 0),
          ],
        );

        KSwitchRow switchRow() => tester.widget<KSwitchRow>(
          find.widgetWithText(KSwitchRow, 'Random skin per track'),
        );

        // 1 readable + 1 unreadable -> disabled under 2 readable skins.
        expect(switchRow().onChanged, isNull);
        expect(switchRow().value, isFalse);
        expect(find.text('Needs at least 2 installed skins.'), findsOneWidget);

        // Placement: under active style description, above ★ row.
        final descY = tester
            .getBottomLeft(
              find.text("Vertical bars drawn from the track's waveform."),
            )
            .dy;
        final switchY = tester
            .getTopLeft(
              find.widgetWithText(KSwitchRow, 'Random skin per track'),
            )
            .dy;
        final starY = tester
            .getTopLeft(find.text('While a track has no waveform'))
            .dy;
        expect(switchY, greaterThan(descY));
        expect(starY, greaterThan(switchY));

        // Add second readable skin -> 2 readable (out of 3 installed) -> enabled.
        fake.emit([s1, s2, s3Broken]);
        await tester.pumpAndSettle();
        expect(switchRow().onChanged, isNotNull);
        expect(switchRow().value, isFalse);
        expect(find.text('Each track shows a different skin.'), findsOneWidget);

        // Decode failure on s2 drops readable to 1 -> disabled again.
        h.container.read(skinDecodeFailuresProvider.notifier).markFailed(s2);
        await tester.pumpAndSettle();
        expect(switchRow().onChanged, isNull);
        expect(find.text('Needs at least 2 installed skins.'), findsOneWidget);
      },
    );

    testWidgets(
      'turning random on shows "Showing on this track" only on the active skin (never built-ins); tap card turns random off with SnackBar + Undo restoring both',
      (tester) async {
        final semantics = tester.ensureSemantics();
        final s1 = _skin(
          1,
          name: 'Alpha',
          description: 'Alpha bars.',
          hasUpdate: true,
          readAsset: validReader,
        );
        final s2 = _skin(
          2,
          name: 'Beta',
          description: 'Beta bars.',
          readAsset: validReader,
        );
        final store = MemorySettingsStore();
        await store.write('playback.seek_bar_style', 'dots');

        final h = await pumpSettings(
          tester,
          location: SettingsPaths.seekBar,
          size: const Size(400, 1800),
          reduceMotion: true,
          scaffold: true,
          store: store,
          overrides: [
            _FakeInstalledSkins(AsyncData(InstalledSkinSeekStyles([s1, s2])))
                .asOverride,
            seekSkinRandomPickProvider.overrideWithValue((_) => 0),
          ],
        );

        KSeekStyleCard card(String title) =>
            tester.widget<KSeekStyleCard>(_cardByTitle(title));
        KSwitchRow switchRow() => tester.widget<KSwitchRow>(
          find.widgetWithText(KSwitchRow, 'Random skin per track'),
        );

        // Before turning random on: Dots selected, no "Showing on this track".
        expect(_selectedCard('Dots'), findsOneWidget);
        expect(find.text('Showing on this track'), findsNothing);

        // Turn random ON -> Alpha is picked and shows "Showing on this track".
        await tester.ensureVisible(
          find.widgetWithText(KSwitchRow, 'Random skin per track'),
        );
        await tester.tap(
          find.widgetWithText(KSwitchRow, 'Random skin per track'),
        );
        await tester.pumpAndSettle();

        expect(switchRow().value, isTrue);
        expect(store.read('playback.seek_skin_random'), isTrue);
        expect(store.read('playback.seek_skin_before_random'), 'dots');
        expect(store.read('playback.seek_bar_style'), 'dots');
        expect(_selectedCard('Alpha'), findsOneWidget);
        expect(card('Alpha').status, 'Showing on this track');
        expect(card('Beta').status, isNull);
        for (final builtin in const [
          'Bars',
          'Dots',
          'Line',
          'Mirror',
          'Squiggle',
          'Strands',
          'Flat bar',
        ]) {
          expect(card(builtin).status, isNull);
        }
        expect(find.text('Alpha bars.'), findsOneWidget);
        expect(
          tester.getSemantics(_cardByTitle('Alpha')).hint,
          contains('Showing on this track'),
        );

        // Tap a built-in card (Line) while random is on -> chooses Line, turns
        // random off, SnackBar says so, Undo restores BOTH style and switch.
        await _tapCard(tester, 'Line');
        await tester.pumpAndSettle();

        expect(switchRow().value, isFalse);
        expect(store.read('playback.seek_skin_random'), isFalse);
        expect(store.read('playback.seek_bar_style'), 'line');
        expect(_selectedCard('Line'), findsOneWidget);
        expect(find.text('Showing on this track'), findsNothing);
        expect(
          find.text('Using Line. Random skin turned off.'),
          findsOneWidget,
        );
        expect(find.text('Undo'), findsOneWidget);

        // Tap Undo -> restores Dots (before random) AND random switch ON.
        await tester.tap(find.text('Undo'));
        await tester.pumpAndSettle();

        expect(switchRow().value, isTrue);
        expect(store.read('playback.seek_skin_random'), isTrue);
        expect(store.read('playback.seek_bar_style'), 'dots');
        expect(card('Alpha').status, 'Showing on this track');

        // Tap the currently shown random skin card (Alpha) itself while random
        // is on -> locks to Alpha and turns random off (does NOT open options).
        await _tapCard(tester, 'Alpha');
        await tester.pumpAndSettle();

        expect(_open(tester), isFalse);
        expect(switchRow().value, isFalse);
        expect(store.read('playback.seek_bar_style'), 'skin:${_skinId(1)}');
        expect(
          find.text('Using Alpha. Random skin turned off.'),
          findsOneWidget,
        );

        // Undo again -> back to random ON, then turn switch OFF -> restores Dots.
        await tester.tap(find.text('Undo'));
        await tester.pumpAndSettle();
        expect(switchRow().value, isTrue);

        await tester.ensureVisible(
          find.widgetWithText(KSwitchRow, 'Random skin per track'),
        );
        await tester.tap(
          find.widgetWithText(KSwitchRow, 'Random skin per track'),
        );
        await tester.pumpAndSettle();
        expect(switchRow().value, isFalse);
        expect(h.container.read(seekSkinRandomProvider), isFalse);
        expect(_selectedCard('Dots'), findsOneWidget);
        expect(find.text('Showing on this track'), findsNothing);

        semantics.dispose();
      },
    );

    testWidgets(
      'Vietnamese locale uses exact mockup wording for switch, second line, and SnackBar',
      (tester) async {
        final s1 = _skin(1, name: 'Neon', readAsset: validReader);
        final s2 = _skin(2, name: 'Snail', readAsset: validReader);
        final fake = _FakeInstalledSkins(
          AsyncData(InstalledSkinSeekStyles([s1])),
        );

        await pumpSettings(
          tester,
          location: SettingsPaths.seekBar,
          locale: const Locale('vi'),
          size: const Size(400, 1800),
          reduceMotion: true,
          scaffold: true,
          overrides: [
            fake.asOverride,
            seekSkinRandomPickProvider.overrideWithValue((_) => 0),
          ],
        );

        expect(find.text('Đổi ngẫu nhiên theo từng bài'), findsOneWidget);
        expect(find.text('Cần ít nhất 2 skin đã cài.'), findsOneWidget);

        fake.emit([s1, s2]);
        await tester.pumpAndSettle();
        expect(find.text('Mỗi bài hiện một skin khác.'), findsOneWidget);

        await tester.ensureVisible(find.text('Đổi ngẫu nhiên theo từng bài'));
        await tester.tap(find.text('Đổi ngẫu nhiên theo từng bài'));
        await tester.pumpAndSettle();
        expect(find.text('Đang hiện ở bài này'), findsOneWidget);

        await _tapCard(tester, 'Chấm');
        await tester.pumpAndSettle();
        expect(
          find.text('Đang dùng Chấm. Đã tắt đổi ngẫu nhiên.'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'stored random flag acting as off (< 2 readable): card tap uses plain SnackBar and Undo restores stored random flag',
      (tester) async {
        final s1 = _skin(1, name: 'Alpha', readAsset: validReader);
        final s2 = _skin(2, name: 'Beta', readAsset: validReader);
        final store = MemorySettingsStore();
        await store.write('playback.seek_bar_style', 'dots');
        await store.write('playback.seek_skin_random', true);
        await store.write('playback.seek_skin_before_random', 'dots');

        final h = await pumpSettings(
          tester,
          location: SettingsPaths.seekBar,
          size: const Size(400, 1800),
          reduceMotion: true,
          scaffold: true,
          store: store,
          overrides: [
            _FakeInstalledSkins(AsyncData(InstalledSkinSeekStyles([s1, s2])))
                .asOverride,
            seekSkinRandomPickProvider.overrideWithValue((_) => 0),
          ],
        );

        // Drop readable to 1 via decode failure -> random stays stored true
        // while acting as off.
        h.container.read(skinDecodeFailuresProvider.notifier).markFailed(s2);
        await tester.pumpAndSettle();
        expect(store.read('playback.seek_skin_random'), isTrue);

        // Tap Line -> plain SnackBar ("Using Line."), clears stored flag.
        await _tapCard(tester, 'Line');
        await tester.pumpAndSettle();
        expect(find.text('Using Line.'), findsOneWidget);
        expect(find.text('Using Line. Random skin turned off.'), findsNothing);
        expect(store.read('playback.seek_skin_random'), isFalse);

        // Tap Undo -> restores stored random flag back to true.
        await tester.tap(find.text('Undo'));
        await tester.pumpAndSettle();
        expect(store.read('playback.seek_skin_random'), isTrue);
        expect(store.read('playback.seek_bar_style'), 'dots');
      },
    );

    testWidgets(
      'include built-in styles sub-switch unlocks random with 0-1 skins, updates subtitle without count, marks active built-in card, and notifies when turning off turns random off',
      (tester) async {
        final store = MemorySettingsStore();
        await store.write('playback.seek_bar_style', 'dots');
        final fake = _FakeInstalledSkins(
          AsyncData(InstalledSkinSeekStyles(const [])),
        );

        await pumpSettings(
          tester,
          location: SettingsPaths.seekBar,
          size: const Size(400, 1800),
          reduceMotion: true,
          scaffold: true,
          store: store,
          overrides: [
            fake.asOverride,
            // 0 skins + 7 built-ins excluding Dots -> index 0 picks Bars.
            seekSkinRandomPickProvider.overrideWithValue((_) => 0),
          ],
        );

        KSeekStyleCard card(String title) =>
            tester.widget<KSeekStyleCard>(_cardByTitle(title));
        KSwitchRow randomRow() => tester.widget<KSwitchRow>(
          find.widgetWithText(KSwitchRow, 'Random skin per track'),
        );
        KSwitchRow builtinsRow() => tester.widget<KSwitchRow>(
          find.widgetWithText(KSwitchRow, 'Include built-in styles'),
        );

        // Sub-switch is always visible, default off, no subtitle, independent.
        expect(builtinsRow().value, isFalse);
        expect(builtinsRow().subtitle, isNull);
        expect(builtinsRow().onChanged, isNotNull);

        // With 0 skins and sub-switch off: random is locked with NeedTwo line.
        expect(randomRow().onChanged, isNull);
        expect(find.text('Needs at least 2 installed skins.'), findsOneWidget);

        // Turn sub-switch ON -> unlocks random switch with built-in subtitle
        // (no count!) even with 0 installed skins.
        await tester.ensureVisible(
          find.widgetWithText(KSwitchRow, 'Include built-in styles'),
        );
        await tester.tap(
          find.widgetWithText(KSwitchRow, 'Include built-in styles'),
        );
        await tester.pumpAndSettle();

        expect(builtinsRow().value, isTrue);
        expect(store.read('playback.seek_skin_random_builtins'), isTrue);
        expect(randomRow().onChanged, isNotNull);
        expect(find.text('Needs at least 2 installed skins.'), findsNothing);
        expect(
          find.text(
            'Each track shows a different style, built-in ones included.',
          ),
          findsOneWidget,
        );

        // Turn random ON -> picks built-in Bars and marks its card with
        // "Showing on this track".
        await tester.ensureVisible(
          find.widgetWithText(KSwitchRow, 'Random skin per track'),
        );
        await tester.tap(
          find.widgetWithText(KSwitchRow, 'Random skin per track'),
        );
        await tester.pumpAndSettle();

        expect(randomRow().value, isTrue);
        expect(_selectedCard('Bars'), findsOneWidget);
        expect(card('Bars').status, 'Showing on this track');
        expect(card('Dots').status, isNull);

        // Turn sub-switch OFF while < 2 readable skins -> random turns off
        // automatically, restores Dots, and shows the auto-off SnackBar.
        await tester.ensureVisible(
          find.widgetWithText(KSwitchRow, 'Include built-in styles'),
        );
        await tester.tap(
          find.widgetWithText(KSwitchRow, 'Include built-in styles'),
        );
        await tester.pumpAndSettle();

        expect(builtinsRow().value, isFalse);
        expect(randomRow().value, isFalse);
        expect(randomRow().onChanged, isNull);
        expect(store.read('playback.seek_skin_random'), isFalse);
        expect(store.read('playback.seek_skin_random_builtins'), isFalse);
        expect(_selectedCard('Dots'), findsOneWidget);
        expect(card('Bars').status, isNull);
        expect(
          find.text(
            'Random skin turned off with fewer than 2 readable skins left.',
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'Vietnamese locale shows exact wording for include built-in styles sub-switch, subtitle, built-in badge, and auto-off SnackBar',
      (tester) async {
        final fake = _FakeInstalledSkins(
          AsyncData(InstalledSkinSeekStyles(const [])),
        );

        await pumpSettings(
          tester,
          location: SettingsPaths.seekBar,
          locale: const Locale('vi'),
          size: const Size(400, 1800),
          reduceMotion: true,
          scaffold: true,
          overrides: [
            fake.asOverride,
            seekSkinRandomPickProvider.overrideWithValue((_) => 0),
          ],
        );

        expect(find.text('Gồm cả kiểu có sẵn'), findsOneWidget);
        expect(find.text('Cần ít nhất 2 skin đã cài.'), findsOneWidget);

        await tester.ensureVisible(find.text('Gồm cả kiểu có sẵn'));
        await tester.tap(find.text('Gồm cả kiểu có sẵn'));
        await tester.pumpAndSettle();

        expect(
          find.text('Mỗi bài hiện một kiểu khác, gồm cả kiểu có sẵn.'),
          findsOneWidget,
        );

        await tester.ensureVisible(find.text('Đổi ngẫu nhiên theo từng bài'));
        await tester.tap(find.text('Đổi ngẫu nhiên theo từng bài'));
        await tester.pumpAndSettle();
        expect(find.text('Đang hiện ở bài này'), findsOneWidget);

        await tester.ensureVisible(find.text('Gồm cả kiểu có sẵn'));
        await tester.tap(find.text('Gồm cả kiểu có sẵn'));
        await tester.pumpAndSettle();
        expect(
          find.text('Đã tắt đổi ngẫu nhiên vì còn dưới 2 skin đọc được.'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'throwing settings store on switch, card tap, and Undo logs warnings instead of escaping zone',
      (tester) async {
        final s1 = _skin(1, name: 'Alpha', readAsset: validReader);
        final s2 = _skin(2, name: 'Beta', readAsset: validReader);
        final store = _ThrowingStore();
        final logs = <LogRecord>[];
        final logSub = Logger('seek_bar_skins_page').onRecord.listen(logs.add);
        addTearDown(logSub.cancel);

        await pumpSettings(
          tester,
          location: SettingsPaths.seekBar,
          size: const Size(400, 1800),
          reduceMotion: true,
          scaffold: true,
          store: store,
          overrides: [
            _FakeInstalledSkins(AsyncData(InstalledSkinSeekStyles([s1, s2])))
                .asOverride,
            seekSkinRandomPickProvider.overrideWithValue((_) => 0),
          ],
        );

        store.failWrites = true;

        // Toggle switch ON with throwing store.
        await tester.ensureVisible(
          find.widgetWithText(KSwitchRow, 'Random skin per track'),
        );
        await tester.tap(
          find.widgetWithText(KSwitchRow, 'Random skin per track'),
        );
        await tester.pumpAndSettle();

        // Tap a card (Line) with throwing store.
        await _tapCard(tester, 'Line');
        await tester.pumpAndSettle();

        // Tap Undo with throwing store.
        await tester.tap(find.text('Undo'));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(logs.length, greaterThanOrEqualTo(3));
      },
    );

    testWidgets(
      'initial skin list loading locks both random switches, shows stored values and normal subtitle, and ignores taps',
      (tester) async {
        // Case 1: stored false/false while loading -> both locked, false,
        // normal subtitle (no NeedTwo line), taps write nothing.
        final storeOff = _ThrowingStore();
        final fakeOff = _FakeInstalledSkins(const AsyncLoading());
        await pumpSettings(
          tester,
          location: SettingsPaths.seekBar,
          size: const Size(400, 1800),
          reduceMotion: true,
          scaffold: true,
          store: storeOff,
          overrides: [
            fakeOff.asOverride,
            seekSkinRandomPickProvider.overrideWithValue((_) => 0),
          ],
        );

        KSwitchRow randomRow() => tester.widget<KSwitchRow>(
          find.widgetWithText(KSwitchRow, 'Random skin per track'),
        );
        KSwitchRow builtinsRow() => tester.widget<KSwitchRow>(
          find.widgetWithText(KSwitchRow, 'Include built-in styles'),
        );

        expect(randomRow().onChanged, isNull);
        expect(builtinsRow().onChanged, isNull);
        expect(randomRow().value, isFalse);
        expect(builtinsRow().value, isFalse);
        expect(find.text('Each track shows a different skin.'), findsOneWidget);
        expect(find.text('Needs at least 2 installed skins.'), findsNothing);

        await tester.ensureVisible(
          find.widgetWithText(KSwitchRow, 'Include built-in styles'),
        );
        await tester.tap(
          find.widgetWithText(KSwitchRow, 'Include built-in styles'),
        );
        await tester.tap(
          find.widgetWithText(KSwitchRow, 'Random skin per track'),
        );
        await tester.pumpAndSettle();
        expect(storeOff.writeCount, 0);
        expect(randomRow().value, isFalse);
        expect(builtinsRow().value, isFalse);

        // Case 2: stored true/true while loading -> both locked, showing stored
        // true values (never false while pending) and built-ins subtitle.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        final storeOn = _ThrowingStore();
        await storeOn.write('playback.seek_bar_style', 'dots');
        await storeOn.write('playback.seek_skin_before_random', 'dots');
        await storeOn.write('playback.seek_skin_random', true);
        await storeOn.write('playback.seek_skin_random_builtins', true);
        storeOn.writeCount = 0;

        final fakeOn = _FakeInstalledSkins(const AsyncLoading());
        await pumpSettings(
          tester,
          location: SettingsPaths.seekBar,
          size: const Size(400, 1800),
          reduceMotion: true,
          scaffold: true,
          store: storeOn,
          overrides: [
            fakeOn.asOverride,
            seekSkinRandomPickProvider.overrideWithValue((_) => 0),
          ],
        );

        expect(randomRow().onChanged, isNull);
        expect(builtinsRow().onChanged, isNull);
        expect(randomRow().value, isTrue);
        expect(builtinsRow().value, isTrue);
        expect(
          find.text(
            'Each track shows a different style, built-in ones included.',
          ),
          findsOneWidget,
        );
        expect(find.text('Needs at least 2 installed skins.'), findsNothing);

        await tester.ensureVisible(
          find.widgetWithText(KSwitchRow, 'Include built-in styles'),
        );
        await tester.tap(
          find.widgetWithText(KSwitchRow, 'Include built-in styles'),
        );
        await tester.tap(
          find.widgetWithText(KSwitchRow, 'Random skin per track'),
        );
        await tester.pumpAndSettle();
        expect(storeOn.writeCount, 0);
        expect(storeOn.read('playback.seek_skin_random'), isTrue);
        expect(storeOn.read('playback.seek_skin_random_builtins'), isTrue);
      },
    );

    testWidgets(
      'initial skin read error locks both random switches with error subtitle, and recovery unlocks and applies normal rules',
      (tester) async {
        final s1 = _skin(1, name: 'Alpha', readAsset: validReader);
        final store = _ThrowingStore();
        await store.write('playback.seek_bar_style', 'dots');
        await store.write('playback.seek_skin_before_random', 'dots');
        await store.write('playback.seek_skin_random', true);
        await store.write('playback.seek_skin_random_builtins', true);
        store.writeCount = 0;

        final fake = _FakeInstalledSkins(
          AsyncError(StateError('read failed'), StackTrace.current),
        );
        await pumpSettings(
          tester,
          location: SettingsPaths.seekBar,
          size: const Size(400, 1800),
          reduceMotion: true,
          scaffold: true,
          store: store,
          overrides: [
            fake.asOverride,
            seekSkinRandomPickProvider.overrideWithValue((_) => 0),
          ],
        );

        KSwitchRow randomRow() => tester.widget<KSwitchRow>(
          find.widgetWithText(KSwitchRow, 'Random skin per track'),
        );
        KSwitchRow builtinsRow() => tester.widget<KSwitchRow>(
          find.widgetWithText(KSwitchRow, 'Include built-in styles'),
        );

        expect(randomRow().onChanged, isNull);
        expect(builtinsRow().onChanged, isNull);
        expect(randomRow().value, isTrue);
        expect(builtinsRow().value, isTrue);
        expect(find.text("Couldn't load the skin list."), findsOneWidget);
        expect(find.text('Needs at least 2 installed skins.'), findsNothing);

        // Tapping while locked writes nothing.
        await tester.ensureVisible(
          find.widgetWithText(KSwitchRow, 'Include built-in styles'),
        );
        await tester.tap(
          find.widgetWithText(KSwitchRow, 'Include built-in styles'),
        );
        await tester.pumpAndSettle();
        expect(store.writeCount, 0);
        expect(store.read('playback.seek_skin_random'), isTrue);
        expect(store.read('playback.seek_skin_random_builtins'), isTrue);

        // Recovery with 1 skin unlocks both switches and restores normal rules.
        fake.emit([s1]);
        await tester.pumpAndSettle();
        expect(randomRow().onChanged, isNotNull);
        expect(builtinsRow().onChanged, isNotNull);
        expect(randomRow().value, isTrue);
        expect(builtinsRow().value, isTrue);
        expect(find.text("Couldn't load the skin list."), findsNothing);
        expect(
          find.text(
            'Each track shows a different style, built-in ones included.',
          ),
          findsOneWidget,
        );

        // Disabling built-ins now turns random off with SnackBar & NeedTwo.
        await tester.ensureVisible(
          find.widgetWithText(KSwitchRow, 'Include built-in styles'),
        );
        await tester.tap(
          find.widgetWithText(KSwitchRow, 'Include built-in styles'),
        );
        await tester.pumpAndSettle();
        expect(
          find.text(
            'Random skin turned off with fewer than 2 readable skins left.',
          ),
          findsOneWidget,
        );
        expect(find.text('Needs at least 2 installed skins.'), findsOneWidget);
        expect(randomRow().onChanged, isNull);
        expect(randomRow().value, isFalse);
        expect(builtinsRow().value, isFalse);
        expect(store.read('playback.seek_skin_random'), isFalse);
        expect(store.read('playback.seek_skin_random_builtins'), isFalse);

        // Vietnamese locale uses existing skinsLoadFailed wording on error.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        final fakeVi = _FakeInstalledSkins(
          AsyncError(StateError('read failed'), StackTrace.current),
        );
        await pumpSettings(
          tester,
          location: SettingsPaths.seekBar,
          locale: const Locale('vi'),
          size: const Size(400, 1800),
          reduceMotion: true,
          scaffold: true,
          overrides: [
            fakeVi.asOverride,
            seekSkinRandomPickProvider.overrideWithValue((_) => 0),
          ],
        );
        expect(find.text('Không tải được danh sách skin.'), findsOneWidget);
        expect(find.text('Cần ít nhất 2 skin đã cài.'), findsNothing);
      },
    );

    testWidgets(
      'rejected writes on includeBuiltins auto-off path do not show turned-off SnackBar and reconcile UI to store in both rejection orders',
      (tester) async {
        final s1 = _skin(1, name: 'Alpha', readAsset: validReader);
        final logs = <LogRecord>[];
        final logSub = Logger('seek_bar_skins_page').onRecord.listen(logs.add);
        addTearDown(logSub.cancel);

        KSwitchRow randomRow() => tester.widget<KSwitchRow>(
          find.widgetWithText(KSwitchRow, 'Random skin per track'),
        );
        KSwitchRow builtinsRow() => tester.widget<KSwitchRow>(
          find.widgetWithText(KSwitchRow, 'Include built-in styles'),
        );

        // Order 1: built-ins write rejects -> no SnackBar, warning logged,
        // both switches stay on and unlocked matching store.
        final store1 = _ThrowingStore();
        await store1.write('playback.seek_bar_style', 'dots');
        await store1.write('playback.seek_skin_before_random', 'dots');
        await store1.write('playback.seek_skin_random', true);
        await store1.write('playback.seek_skin_random_builtins', true);

        await pumpSettings(
          tester,
          location: SettingsPaths.seekBar,
          size: const Size(400, 1800),
          reduceMotion: true,
          scaffold: true,
          store: store1,
          overrides: [
            _FakeInstalledSkins(AsyncData(InstalledSkinSeekStyles([s1])))
                .asOverride,
            seekSkinRandomPickProvider.overrideWithValue((_) => 0),
          ],
        );

        store1.failKeys = const {'playback.seek_skin_random_builtins'};
        await tester.ensureVisible(
          find.widgetWithText(KSwitchRow, 'Include built-in styles'),
        );
        await tester.tap(
          find.widgetWithText(KSwitchRow, 'Include built-in styles'),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(logs, hasLength(1));
        expect(
          find.text(
            'Random skin turned off with fewer than 2 readable skins left.',
          ),
          findsNothing,
        );
        expect(builtinsRow().value, isTrue);
        expect(randomRow().value, isTrue);
        expect(randomRow().onChanged, isNotNull);
        expect(store1.read('playback.seek_skin_random_builtins'), isTrue);
        expect(store1.read('playback.seek_skin_random'), isTrue);

        // Order 2: built-ins write succeeds, random-off write rejects -> no
        // SnackBar, warning logged, built-ins stays false matching store and
        // random remains stored true while locked under < 2 skins.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        final store2 = _ThrowingStore();
        await store2.write('playback.seek_bar_style', 'dots');
        await store2.write('playback.seek_skin_before_random', 'dots');
        await store2.write('playback.seek_skin_random', true);
        await store2.write('playback.seek_skin_random_builtins', true);

        await pumpSettings(
          tester,
          location: SettingsPaths.seekBar,
          size: const Size(400, 1800),
          reduceMotion: true,
          scaffold: true,
          store: store2,
          overrides: [
            _FakeInstalledSkins(AsyncData(InstalledSkinSeekStyles([s1])))
                .asOverride,
            seekSkinRandomPickProvider.overrideWithValue((_) => 0),
          ],
        );

        store2.failKeys = const {'playback.seek_skin_random'};
        await tester.ensureVisible(
          find.widgetWithText(KSwitchRow, 'Include built-in styles'),
        );
        await tester.tap(
          find.widgetWithText(KSwitchRow, 'Include built-in styles'),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(logs, hasLength(2));
        expect(
          find.text(
            'Random skin turned off with fewer than 2 readable skins left.',
          ),
          findsNothing,
        );
        expect(builtinsRow().value, isFalse);
        expect(randomRow().onChanged, isNull);
        expect(store2.read('playback.seek_skin_random_builtins'), isFalse);
        expect(store2.read('playback.seek_skin_random'), isTrue);
      },
    );

    testWidgets(
      'enabling Include built-in styles with rejecting store reverts UI to false and keeps random locked',
      (tester) async {
        final store = _ThrowingStore();
        final logs = <LogRecord>[];
        final logSub = Logger('seek_bar_skins_page').onRecord.listen(logs.add);
        addTearDown(logSub.cancel);

        await pumpSettings(
          tester,
          location: SettingsPaths.seekBar,
          size: const Size(400, 1800),
          reduceMotion: true,
          scaffold: true,
          store: store,
          overrides: [
            _FakeInstalledSkins(AsyncData(InstalledSkinSeekStyles(const [])))
                .asOverride,
            seekSkinRandomPickProvider.overrideWithValue((_) => 0),
          ],
        );

        KSwitchRow randomRow() => tester.widget<KSwitchRow>(
          find.widgetWithText(KSwitchRow, 'Random skin per track'),
        );
        KSwitchRow builtinsRow() => tester.widget<KSwitchRow>(
          find.widgetWithText(KSwitchRow, 'Include built-in styles'),
        );

        expect(builtinsRow().value, isFalse);
        expect(randomRow().onChanged, isNull);

        store.failWrites = true;
        await tester.ensureVisible(
          find.widgetWithText(KSwitchRow, 'Include built-in styles'),
        );
        await tester.tap(
          find.widgetWithText(KSwitchRow, 'Include built-in styles'),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(logs, isNotEmpty);
        expect(builtinsRow().value, isFalse);
        expect(randomRow().onChanged, isNull);
        expect(find.text('Needs at least 2 installed skins.'), findsOneWidget);
      },
    );
  });

  group('phase 6a wiring: entry route, actions, and decode-failure Retry', () {
    testWidgets(
      'Appearance settings opens SeekBarSkinsPage at SettingsPaths.seekBar',
      (tester) async {
        final h = await pumpSettings(
          tester,
          location: SettingsPaths.appearance,
          size: const Size(400, 1000),
          reduceMotion: true,
        );
        await tester.ensureVisible(find.text('Seek bar'));
        await tester.tap(find.text('Seek bar'));
        await tester.pumpAndSettle();
        expect(
          h.router.routerDelegate.currentConfiguration.last.matchedLocation,
          SettingsPaths.seekBar,
        );
        expect(find.byType(SeekBarSkinsPage), findsOneWidget);
      },
    );

    testWidgets(
      'default seekBarSkinActionsProvider opens SkinStorePage from Store and + Add',
      (tester) async {
        final emptyFixture = SkinStoreFixture();
        final hEmpty = await pumpSettings(
          tester,
          location: SettingsPaths.seekBar,
          size: const Size(400, 1400),
          reduceMotion: true,
          scaffold: true,
          overrides: emptyFixture.overrides(),
        );

        // "+ Add" opens SkinStorePage at SkinPaths.store.
        await tester.ensureVisible(find.text('Add'));
        await tester.tap(find.text('Add'));
        await tester.pumpAndSettle();
        expect(
          hEmpty
              .router
              .routerDelegate
              .currentConfiguration
              .last
              .matchedLocation,
          SkinPaths.store,
        );
        expect(find.byType(SkinStorePage), findsOneWidget);

        // Back returns to SeekBarSkinsPage; "Store" text button opens store too.
        await tester.tap(byIconButton('Back'));
        await tester.pumpAndSettle();
        expect(find.byType(SeekBarSkinsPage), findsOneWidget);
        await tester.tap(_store);
        await tester.pumpAndSettle();
        expect(find.byType(SkinStorePage), findsOneWidget);
      },
    );

    testWidgets(
      'default seekBarSkinActionsProvider invokes removeSkinFlow from the skin options',
      (tester) async {
        final neon = skinStoreItemOf(
          1,
          id: 'neon',
          name: 'Neon',
          state: SkinStoreItemState.installed,
        );
        final withSkin = SkinStoreFixture(items: [neon]);
        await pumpSettings(
          tester,
          location: SettingsPaths.seekBar,
          size: const Size(400, 1400),
          reduceMotion: true,
          scaffold: true,
          overrides: withSkin.overrides(),
        );
        await _longPressCard(tester, 'Neon');
        await tester.pumpAndSettle();
        await _middle(tester, byIconButton('Remove skin Neon'));
        await tester.tap(byIconButton('Remove skin Neon'));
        await tester.pumpAndSettle();
        expect(find.text('Remove Neon?'), findsOneWidget);
        await tester.tap(find.widgetWithText(FilledButton, 'Remove'));
        await tester.pumpAndSettle();
        expect(withSkin.skinOps.removedIds, [neon.installId]);
      },
    );

    testWidgets(
      'Retry on a decode-failed skin card clears skinDecodeFailuresProvider and re-reads assets',
      (tester) async {
        final valid = (await tester.runAsync(_validPng))!;
        final codec = FakeCodecFactory();
        var shouldFail = true;
        var assetReads = 0;
        const spriteSpec = SeekbarSpec(
          track: FlatTrack(),
          thumb: SpriteThumb(
            image: 'assets/t.png',
            width: 16,
            height: 16,
            anchorX: 0.5,
            anchorY: 0.5,
          ),
        );
        final flaky = InstalledSkinSeekStyle(
          installId: _skinId(1),
          name: 'Flaky',
          version: 1,
          sha256: 'sha-1',
          revision: 1,
          spec: spriteSpec,
          previewLight: 'seekbar-light.png',
          previewDark: 'seekbar-dark.png',
          readAsset: (name) async {
            assetReads++;
            if (shouldFail) return null;
            return valid;
          },
          readPreview: (_) async => valid,
        );
        final pkgBroken = _skin(
          2,
          name: 'MissingPkg',
          unreadable: UnreadableReason.packageMissing,
        );

        final store = MemorySettingsStore();
        await store.write(
          seekStyleChoiceSetting.key,
          SkinSeekStyle(flaky.installId).wire,
        );

        final h = await pumpSettings(
          tester,
          location: SettingsPaths.seekBar,
          size: const Size(400, 1800),
          reduceMotion: true,
          scaffold: true,
          store: store,
          overrides: [
            _FakeInstalledSkins(
              AsyncData(InstalledSkinSeekStyles([flaky, pkgBroken])),
            ).asOverride,
            seekSkinLoaderProvider.overrideWithValue(codec.loader()),
          ],
        );

        // Initial decode of the chosen Flaky skin fails and marks it unreadable.
        await pumpUntil(
          tester,
          () => h.container.read(skinDecodeFailuresProvider).isFailed(flaky),
          what: 'flaky skin marked failed in skinDecodeFailuresProvider',
        );
        await tester.pumpAndSettle();

        expect(
          tester.widget<KSeekStyleCard>(_cardByTitle('Flaky')).unreadable,
          isTrue,
        );
        // Package-missing: its dialog does NOT offer decode Retry.
        await _tapCard(tester, 'MissingPkg');
        await tester.pumpAndSettle();
        expect(_retry, findsNothing);
        await tester.tap(find.widgetWithText(TextButton, 'Close'));
        await tester.pumpAndSettle();

        // Tapping Retry while still broken re-reads and returns to unreadable.
        final readsBefore = assetReads;
        await _tapCard(tester, 'Flaky');
        await tester.pumpAndSettle();
        final retryBtn = _retry;
        expect(retryBtn, findsOneWidget);
        await tester.ensureVisible(retryBtn);
        await tester.tap(retryBtn);
        await pumpUntil(
          tester,
          () =>
              assetReads > readsBefore &&
              h.container.read(skinDecodeFailuresProvider).isFailed(flaky),
          what: 'retry re-read and re-marked still-broken skin',
        );
        await tester.pumpAndSettle();
        expect(
          tester.widget<KSeekStyleCard>(_cardByTitle('Flaky')).unreadable,
          isTrue,
        );

        // Now fix the asset and use the notice's own Retry -> failure clears,
        // re-reads, and card becomes readable and selected again.
        shouldFail = false;
        final readsBeforeRecover = assetReads;
        final noticeRetry = find.descendant(
          of: find.byType(KInlineNotice),
          matching: find.text('Try again'),
        );
        await tester.ensureVisible(noticeRetry);
        await tester.tap(noticeRetry);
        await pumpUntil(
          tester,
          () =>
              assetReads > readsBeforeRecover &&
              !h.container.read(skinDecodeFailuresProvider).isFailed(flaky),
          what: 'retry cleared failure and decoded recovered skin',
        );
        await tester.pumpAndSettle();
        expect(
          h.container.read(skinDecodeFailuresProvider).isFailed(flaky),
          isFalse,
        );
        expect(
          tester.widget<KSeekStyleCard>(_cardByTitle('Flaky')).unreadable,
          isFalse,
        );
        expect(
          tester.widget<KSeekStyleCard>(_cardByTitle('Flaky')).selected,
          isTrue,
        );
      },
    );

    testWidgets(
      'retrying one of two failed skins only re-reads its assets and preserves the other failure',
      (tester) async {
        final valid = (await tester.runAsync(_validPng))!;
        final codec = FakeCodecFactory();
        var readsA = 0;
        var readsB = 0;
        const spriteSpec = SeekbarSpec(
          track: FlatTrack(),
          thumb: SpriteThumb(
            image: 'assets/t.png',
            width: 16,
            height: 16,
            anchorX: 0.5,
            anchorY: 0.5,
          ),
        );
        final flakyA = InstalledSkinSeekStyle(
          installId: _skinId(1),
          name: 'FlakyA',
          version: 1,
          sha256: 'sha-a',
          revision: 1,
          spec: spriteSpec,
          previewLight: 'seekbar-light.png',
          previewDark: 'seekbar-dark.png',
          readAsset: (_) async {
            readsA++;
            return valid;
          },
          readPreview: (_) async => valid,
        );
        final flakyB = InstalledSkinSeekStyle(
          installId: _skinId(2),
          name: 'FlakyB',
          version: 1,
          sha256: 'sha-b',
          revision: 1,
          spec: spriteSpec,
          previewLight: 'seekbar-light.png',
          previewDark: 'seekbar-dark.png',
          readAsset: (_) async {
            readsB++;
            return null;
          },
          readPreview: (_) async => valid,
        );

        final h = await pumpSettings(
          tester,
          location: SettingsPaths.seekBar,
          size: const Size(400, 1800),
          reduceMotion: true,
          scaffold: true,
          overrides: [
            _FakeInstalledSkins(
              AsyncData(InstalledSkinSeekStyles([flakyA, flakyB])),
            ).asOverride,
            seekSkinLoaderProvider.overrideWithValue(codec.loader()),
          ],
        );

        // Seed both unselected skins as failed.
        h.container.read(skinDecodeFailuresProvider.notifier)
          ..markFailed(flakyA)
          ..markFailed(flakyB);
        await tester.pumpAndSettle();

        expect(readsA, 0);
        expect(readsB, 0);
        expect(
          tester.widget<KSeekStyleCard>(_cardByTitle('FlakyA')).unreadable,
          isTrue,
        );
        expect(
          tester.widget<KSeekStyleCard>(_cardByTitle('FlakyB')).unreadable,
          isTrue,
        );

        await _tapCard(tester, 'FlakyA');
        await tester.pumpAndSettle();
        final retryA = _retry;
        await tester.ensureVisible(retryA);
        await tester.tap(retryA);
        await pumpUntil(
          tester,
          () =>
              readsA > 0 &&
              !h.container.read(skinDecodeFailuresProvider).isFailed(flakyA),
          what: 'FlakyA re-read and recovered on retry',
        );
        await tester.pumpAndSettle();

        // By the retry only: it lets its decode go when it is done.
        expect(readsA, 1);
        expect(readsB, 0);
        expect(
          h.container.read(skinDecodeFailuresProvider).isFailed(flakyA),
          isFalse,
        );
        expect(
          h.container.read(skinDecodeFailuresProvider).isFailed(flakyB),
          isTrue,
        );
        expect(
          tester.widget<KSeekStyleCard>(_cardByTitle('FlakyA')).unreadable,
          isFalse,
        );
        expect(
          tester.widget<KSeekStyleCard>(_cardByTitle('FlakyB')).unreadable,
          isTrue,
        );
      },
    );

    testWidgets(
      'unexpected decode exception during Retry is logged and recorded for the still-current stamp',
      (tester) async {
        final valid = (await tester.runAsync(_validPng))!;
        const spriteSpec = SeekbarSpec(
          track: FlatTrack(),
          thumb: SpriteThumb(
            image: 'assets/t.png',
            width: 16,
            height: 16,
            anchorX: 0.5,
            anchorY: 0.5,
          ),
        );
        final skin = InstalledSkinSeekStyle(
          installId: _skinId(1),
          name: 'Crasher',
          version: 1,
          sha256: 'sha-crash',
          revision: 1,
          spec: spriteSpec,
          previewLight: 'seekbar-light.png',
          previewDark: 'seekbar-dark.png',
          readAsset: (_) async => valid,
          readPreview: (_) async => valid,
        );
        final logs = <LogRecord>[];
        final logSub = Logger('seek_bar_skin_retry').onRecord.listen((r) {
          if (r.loggerName == 'seek_bar_skin_retry') logs.add(r);
        });
        addTearDown(logSub.cancel);

        var decodeCalls = 0;

        final h = await pumpSettings(
          tester,
          location: SettingsPaths.seekBar,
          size: const Size(400, 1800),
          reduceMotion: true,
          scaffold: true,
          overrides: [
            _FakeInstalledSkins(AsyncData(InstalledSkinSeekStyles([skin])))
                .asOverride,
            seekSkinStyleProvider.overrideWith((ref, key) async {
              decodeCalls++;
              throw StateError('unexpected codec crash');
            }),
          ],
        );

        h.container.read(skinDecodeFailuresProvider.notifier).markFailed(skin);
        await tester.pumpAndSettle();

        final retryBtn = _retry;
        await _tapCard(tester, 'Crasher');
        await tester.pumpAndSettle();
        await tester.ensureVisible(retryBtn);
        await tester.tap(retryBtn);
        await pumpUntil(
          tester,
          () =>
              decodeCalls == 1 &&
              h.container.read(skinDecodeFailuresProvider).isFailed(skin),
          what: 'thrown decode error recorded as failure on retry',
        );
        await tester.pumpAndSettle();

        expect(
          logs.any((r) => r.message.contains('Retrying skin decode failed')),
          isTrue,
        );
        expect(
          tester.widget<KSeekStyleCard>(_cardByTitle('Crasher')).unreadable,
          isTrue,
        );
      },
    );

    testWidgets(
      'superseded retry decode exception is ignored when skin stamp updates before failure',
      (tester) async {
        final valid = (await tester.runAsync(_validPng))!;
        const spriteSpec = SeekbarSpec(
          track: FlatTrack(),
          thumb: SpriteThumb(
            image: 'assets/t.png',
            width: 16,
            height: 16,
            anchorX: 0.5,
            anchorY: 0.5,
          ),
        );
        final skin = InstalledSkinSeekStyle(
          installId: _skinId(1),
          name: 'Crasher',
          version: 1,
          sha256: 'sha-crash',
          revision: 1,
          spec: spriteSpec,
          previewLight: 'seekbar-light.png',
          previewDark: 'seekbar-dark.png',
          readAsset: (_) async => valid,
          readPreview: (_) async => valid,
        );
        final updated = InstalledSkinSeekStyle(
          installId: skin.installId,
          name: 'Crasher',
          version: 2,
          sha256: 'sha-v2',
          revision: 2,
          spec: spriteSpec,
          previewLight: 'seekbar-light.png',
          previewDark: 'seekbar-dark.png',
          readAsset: (_) async => valid,
          readPreview: (_) async => valid,
        );
        final pending = Completer<DecodedSkin>();
        final fakeSkins = _FakeInstalledSkins(
          AsyncData(InstalledSkinSeekStyles([skin])),
        );
        final logs = <LogRecord>[];
        final logSub = Logger('seek_bar_skin_retry').onRecord.listen((r) {
          if (r.loggerName == 'seek_bar_skin_retry') logs.add(r);
        });
        addTearDown(logSub.cancel);
        final h = await pumpSettings(
          tester,
          location: SettingsPaths.seekBar,
          size: const Size(400, 1800),
          reduceMotion: true,
          scaffold: true,
          overrides: [
            fakeSkins.asOverride,
            seekSkinStyleProvider.overrideWith((ref, key) => pending.future),
          ],
        );

        h.container.read(skinDecodeFailuresProvider.notifier).markFailed(skin);
        await tester.pumpAndSettle();

        final retryBtn = _retry;
        await _tapCard(tester, 'Crasher');
        await tester.pumpAndSettle();
        await tester.ensureVisible(retryBtn);
        await tester.tap(retryBtn);
        await tester.pump();

        // Update installed skin stamp before old retry future rejects.
        fakeSkins.emit([updated]);
        await tester.pump();
        pending.completeError(StateError('late crash for old stamp'));
        await tester.runAsync(pumpEventQueue);
        await tester.pumpAndSettle();

        expect(
          h.container.read(skinDecodeFailuresProvider).isFailed(updated),
          isFalse,
        );
        expect(h.container.read(skinDecodeFailuresProvider).isEmpty, isTrue);
        expect(
          logs,
          isEmpty,
          reason: 'stale retry error must not log after stamp changed',
        );
      },
    );

    testWidgets(
      'overlapping same-stamp retry ignores late error from the superseded first attempt',
      (tester) async {
        final valid = (await tester.runAsync(_validPng))!;
        const spriteSpec = SeekbarSpec(
          track: FlatTrack(),
          thumb: SpriteThumb(
            image: 'assets/t.png',
            width: 16,
            height: 16,
            anchorX: 0.5,
            anchorY: 0.5,
          ),
        );
        final skin = InstalledSkinSeekStyle(
          installId: _skinId(1),
          name: 'Overlap',
          version: 1,
          sha256: 'sha-overlap',
          revision: 1,
          spec: spriteSpec,
          previewLight: 'seekbar-light.png',
          previewDark: 'seekbar-dark.png',
          readAsset: (_) async => valid,
          readPreview: (_) async => valid,
        );
        final firstAttempt = Completer<DecodedSkin>();
        final secondAttempt = Completer<DecodedSkin>();
        var decodeCalls = 0;
        final logs = <LogRecord>[];
        final logSub = Logger('seek_bar_skin_retry').onRecord.listen((r) {
          if (r.loggerName == 'seek_bar_skin_retry') logs.add(r);
        });
        addTearDown(logSub.cancel);

        final h = await pumpSettings(
          tester,
          location: SettingsPaths.seekBar,
          size: const Size(400, 1800),
          reduceMotion: true,
          scaffold: true,
          overrides: [
            _FakeInstalledSkins(AsyncData(InstalledSkinSeekStyles([skin])))
                .asOverride,
            seekSkinStyleProvider.overrideWith((ref, key) {
              decodeCalls++;
              return decodeCalls == 1
                  ? firstAttempt.future
                  : secondAttempt.future;
            }),
          ],
        );

        h.container.read(skinDecodeFailuresProvider.notifier).markFailed(skin);
        await tester.pumpAndSettle();

        // Trigger first retry via button, then start a second same-stamp retry
        // before the first completes.
        await _tapCard(tester, 'Overlap');
        await tester.pumpAndSettle();
        final retryBtn = _retry;
        await tester.ensureVisible(retryBtn);
        await tester.tap(retryBtn);
        await tester.pump();
        expect(decodeCalls, 1);

        retrySkinDecode(tester.element(_cardByTitle('Overlap')), skin);
        await tester.pump();
        expect(decodeCalls, 2);

        // First (superseded) attempt errors out -> must be ignored completely.
        firstAttempt.completeError(StateError('late first attempt crash'));
        await tester.runAsync(pumpEventQueue);
        await tester.pump();

        expect(h.container.read(skinDecodeFailuresProvider).isEmpty, isTrue);
        expect(logs, isEmpty);

        // Second attempt resolves cleanly.
        secondAttempt.complete(DecodedSkin());
        await tester.runAsync(pumpEventQueue);
        await tester.pumpAndSettle();
        expect(h.container.read(skinDecodeFailuresProvider).isEmpty, isTrue);
        expect(logs, isEmpty);
      },
    );
  });

  group('built-in styles, ★ fallback, and no-waveform preview parity', () {
    testWidgets(
      'choosing each built-in card writes playback.seek_bar_style and header back returns to Appearance',
      (tester) async {
        const names = {
          'bars': 'Bars',
          'dots': 'Dots',
          'line': 'Line',
          'mirror': 'Mirror',
          'squiggle': 'Squiggle',
          'strands': 'Strands',
          'flat': 'Flat bar',
        };
        final h = await pumpSettings(
          tester,
          location: SettingsPaths.seekBar,
          size: const Size(400, 1800),
          reduceMotion: true,
          scaffold: true,
        );
        final order = [...names.entries.skip(1), names.entries.first];
        for (final MapEntry(key: stored, value: label) in order) {
          await tester.pumpAndSettle();
          await _tapCard(tester, label);
          await tester.pumpAndSettle();
          expect(h.store.read('playback.seek_bar_style'), stored);
          expect(_selectedCard(label), findsOneWidget);
        }

        await tester.ensureVisible(find.byType(PageHeader));
        await tester.pumpAndSettle();
        await tester.tap(byIconButton('Back'));
        await tester.pumpAndSettle();
        expect(
          h.router.routerDelegate.currentConfiguration.last.matchedLocation,
          SettingsPaths.appearance,
        );
      },
    );

    testWidgets(
      '★ defaults to Flat bar, moves to another built-in without changing main style, and Xem trước falls back to ★ when track has no waveform',
      (tester) async {
        SeekBarStyle drawn(WidgetTester tester) {
          final bar = tester.widget<SeekDemoBar>(
            find
                .descendant(
                  of: find.byType(SeekPreviewCard),
                  matching: find.byType(SeekDemoBar),
                )
                .first,
          );
          return bar.style ?? bar.draw!.base;
        }

        final h = await pumpSettings(
          tester,
          location: SettingsPaths.seekBar,
          size: const Size(400, 1600),
          reduceMotion: true,
          scaffold: true,
          overrides: [
            playerCreatedProvider.overrideWithValue(true),
            nowPlayingProvider.overrideWith(
              (ref) => Stream.value(const NowPlaying(entryId: 7)),
            ),
            waveformProvider.overrideWith(
              (ref) => Stream.value(
                const WaveformView(entryId: 7, status: WaveformStatus.none),
              ),
            ),
          ],
        );

        // Bars is chosen (needs waveform), track has no waveform -> preview
        // draws ★ Flat bar and shows notice while Bars stays selected.
        expect(drawn(tester), SeekBarStyle.flat);
        expect(find.text('Use ★ Flat bar'), findsOneWidget);
        expect(_selectedCard('Bars'), findsOneWidget);
        expect(
          find.text(
            'This track has no waveform yet, so the fallback style ★ Flat bar '
            'is shown. Bars will show on a track with a waveform.',
          ),
          findsOneWidget,
        );

        // Move ★ to Squiggle -> preview updates to Squiggle, main stays Bars.
        await tester.ensureVisible(find.text('While a track has no waveform'));
        await tester.tap(find.text('While a track has no waveform'));
        await tester.pumpAndSettle();
        await tester.tap(
          find.descendant(
            of: find.byType(SelectionRow),
            matching: find.text('Squiggle'),
          ),
        );
        await tester.pumpAndSettle();
        expect(h.store.read('playback.seek_bar_fallback'), 'squiggle');
        expect(h.store.read('playback.seek_bar_style'), isNull);
        expect(find.text('Use ★ Squiggle'), findsOneWidget);
        expect(drawn(tester), SeekBarStyle.squiggle);
      },
    );
  });

  group('see all', () {
    for (final (where, location) in [
      ('row', SettingsPaths.seekBar),
      ('see all', SettingsPaths.seekBarAll),
    ]) {
      testWidgets('$where: the picture of a skin fills its 5:2 card', (
        tester,
      ) async {
        await pumpSettings(
          tester,
          location: location,
          size: const Size(1440, 1400),
          reduceMotion: true,
          scaffold: true,
          overrides: [
            _FakeInstalledSkins(
              AsyncData(
                InstalledSkinSeekStyles([
                  _skin(1, name: 'Wide', readAsset: (_) async => widePng),
                ]),
              ),
            ).asOverride,
          ],
        );
        await tester.ensureVisible(_cardByTitle('Wide'));
        await tester.pump();
        final card = tester.getSize(
          find.descendant(
            of: _cardByTitle('Wide'),
            matching: find.byType(AspectRatio),
          ),
        );
        final image = find.descendant(
          of: _cardByTitle('Wide'),
          matching: find.byType(Image),
        );
        await pumpUntil(
          tester,
          () => image.evaluate().isNotEmpty,
          what: 'the preview',
        );
        expect(tester.getSize(image), card);
      });
    }

    testWidgets('see all: no card says a tap customises it', (tester) async {
      await pumpSettings(
        tester,
        location: SettingsPaths.seekBarAll,
        reduceMotion: true,
        scaffold: true,
        overrides: [
          _FakeInstalledSkins(
            AsyncData(
              InstalledSkinSeekStyles([
                _skin(1, name: 'Wide', readAsset: (_) async => widePng),
              ]),
            ),
          ).asOverride,
        ],
      );
      final cards = tester.widgetList<KSeekStyleCard>(
        find.byType(KSeekStyleCard),
      );
      expect(cards, isNotEmpty);
      expect(cards.map((c) => c.selectedHint).nonNulls, isEmpty);
    });

    testWidgets('see all: a style is used, the row comes back with it, Undo '
        'restores', (tester) async {
      final h = await pumpSettings(
        tester,
        location: SettingsPaths.seekBar,
        reduceMotion: true,
        scaffold: true,
        overrides: [
          _FakeInstalledSkins(AsyncData(InstalledSkinSeekStyles.empty))
              .asOverride,
        ],
      );
      await tester.tap(
        find.byWidgetPredicate(
          (w) => w is KIconButton && w.tooltip == 'See all',
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('All seek bar styles'), findsOneWidget);
      await _tapCard(tester, 'Flat bar');
      await tester.pumpAndSettle();
      expect(find.text('All seek bar styles'), findsNothing);
      expect(h.store.read('playback.seek_bar_style'), 'flat');
      expect(
        tester.getRect(_cardByTitle('Flat bar')).right,
        lessThanOrEqualTo(400),
      );
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(h.store.read('playback.seek_bar_style'), isNot('flat'));
    });
  });

  group('the head of the options and the unreadable dialog', () {
    Future<SettingsHarness> pumpSkins(
      WidgetTester tester,
      AsyncValue<InstalledSkinSeekStyles> skins, {
      required String choice,
    }) async {
      final store = MemorySettingsStore();
      await store.write('playback.seek_bar_style', choice);
      return pumpSettings(
        tester,
        location: SettingsPaths.seekBar,
        size: const Size(400, 1800),
        reduceMotion: true,
        scaffold: true,
        store: store,
        overrides: [
          _FakeInstalledSkins(skins).asOverride,
          seekSkinRandomPickProvider.overrideWithValue((_) => 0),
        ],
      );
    }

    testWidgets('names the style on the track while random is on', (
      tester,
    ) async {
      await pumpSkins(
        tester,
        AsyncData(
          InstalledSkinSeekStyles([
            _skin(1, name: 'Alpha', readAsset: validReader),
            _skin(2, name: 'Beta', readAsset: validReader),
          ]),
        ),
        choice: 'dots',
      );
      String? detail() => tester.widget<KDisclosureHead>(_head).detail;
      expect(detail(), isNull);
      final random = find.widgetWithText(KSwitchRow, 'Random skin per track');
      await tester.ensureVisible(random);
      await tester.tap(random);
      await tester.pumpAndSettle();
      expect(detail(), 'Alpha');
    });

    testWidgets('cannot be pressed while the chosen skin is being read', (
      tester,
    ) async {
      await pumpSkins(
        tester,
        const AsyncLoading(),
        choice: 'skin:${_skinId(1)}',
      );
      expect(tester.widget<KDisclosureHead>(_head).onTap, isNull);
    });

    testWidgets('an unreadable skin that is not the chosen one says it cannot '
        'be used', (tester) async {
      await pumpSkins(
        tester,
        AsyncData(
          InstalledSkinSeekStyles([
            _skin(
              2,
              name: 'Cracked',
              unreadable: UnreadableReason.broken,
              noSpec: true,
            ),
          ]),
        ),
        choice: 'bars',
      );
      await _tapCard(tester, 'Cracked');
      await tester.pumpAndSettle();
      expect(
        find.textContaining(
          'This skin cannot be used until it can be read again.',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('is kept'), findsNothing);
    });

    testWidgets('opening the page on a skin that fails to decode leaves it at '
        'the top', (tester) async {
      final valid = (await tester.runAsync(_validPng))!;
      final flaky = InstalledSkinSeekStyle(
        installId: _skinId(1),
        name: 'Flaky',
        version: 1,
        sha256: 'sha-1',
        revision: 1,
        spec: const SeekbarSpec(
          track: FlatTrack(),
          thumb: SpriteThumb(
            image: 'assets/t.png',
            width: 16,
            height: 16,
            anchorX: 0.5,
            anchorY: 0.5,
          ),
        ),
        previewLight: 'seekbar-light.png',
        previewDark: 'seekbar-dark.png',
        readAsset: (_) async => null,
        readPreview: (_) async => valid,
      );
      final store = MemorySettingsStore();
      await store.write(
        seekStyleChoiceSetting.key,
        SkinSeekStyle(flaky.installId).wire,
      );
      final h = await pumpSettings(
        tester,
        location: SettingsPaths.seekBar,
        size: const Size(400, 640),
        reduceMotion: true,
        scaffold: true,
        store: store,
        overrides: [
          _FakeInstalledSkins(AsyncData(InstalledSkinSeekStyles([flaky])))
              .asOverride,
          seekSkinLoaderProvider.overrideWithValue(FakeCodecFactory().loader()),
        ],
      );
      await pumpUntil(
        tester,
        () => h.container.read(skinDecodeFailuresProvider).isFailed(flaky),
        what: 'the chosen skin marked failed',
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Flaky cannot be read'), findsOneWidget);
      expect(
        tester
            .state<ScrollableState>(find.byType(Scrollable).first)
            .position
            .pixels,
        0,
      );
    });
  });
}
