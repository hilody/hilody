import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/domain/lyrics_display_prefs.dart';
import 'package:hilody/src/lyrics/domain/lyrics_style_choice.dart';
import 'package:hilody/src/lyrics/domain/lyrics_style.dart';
import 'package:hilody/src/lyrics/state/lyrics_scene_provider.dart';
import 'package:hilody/src/lyrics/state/lyrics_settings.dart';
import 'package:hilody/src/plugins/domain/package/lyrics_spec.dart';
import 'package:hilody/src/plugins/state/skins/installed_skin_lyrics_source.dart';
import 'package:hilody/src/screens/settings/settings_routes.dart';
import 'package:hilody/src/screens/settings/ui/lyrics/lyrics_style_page.dart';
import 'package:hilody/src/screens/skins/store/skin_store_page.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';

import '../../lyrics/support/viet_code_skin.dart';
import '../../plugins/fixtures/lyrics_parts.dart';
import '../../support/memory_settings_store.dart';
import '../skins/support/skin_store_fixtures.dart';
import 'support/settings_host.dart';

/// The line between the words about a style and its own switch.
final _ownLine = find.descendant(
  of: find.byType(KPreviewStrip<LyricsStyleChoice?>),
  matching: find.byType(Divider),
);

Future<Uint8List> _pngOf(int width, int height) async {
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawColor(const Color(0xFF00AA00), BlendMode.src);
  final image = await recorder.endRecording().toImage(width, height);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return data!.buffer.asUint8List();
}

class _FailingStore extends MemorySettingsStore {
  @override
  Future<void> write(String key, Object? value) async =>
      throw StateError('disk full');
}

InstalledLyricsSkinRecord _skin(LyricsSpec? spec) => InstalledLyricsSkinRecord(
  installId: 'skin-00000000000000000000000000000001',
  name: 'Letters',
  spec: spec,
  readPreview: null,
  previewLight: null,
  previewDark: null,
  hasUpdate: false,
);

class _Skins extends InstalledLyricsSkinsSourceNotifier {
  @override
  AsyncValue<List<InstalledLyricsSkinRecord>> build() =>
      AsyncData([_skin(const LyricsSpec(kind: LyricsSkinKind.chat))]);

  void unreadable() => state = AsyncData([_skin(null)]);
}

class _NoSkins extends InstalledLyricsSkinsSourceNotifier {
  @override
  AsyncValue<List<InstalledLyricsSkinRecord>> build() => const AsyncData([]);
}

/// The page without a database: no skin is installed.
final _noSkins = [
  installedLyricsSkinsSourceProvider.overrideWith(_NoSkins.new),
];

class _Listed extends InstalledLyricsSkinsSourceNotifier {
  _Listed(this.first);

  final List<InstalledLyricsSkinRecord> first;

  @override
  AsyncValue<List<InstalledLyricsSkinRecord>> build() => AsyncData(first);

  void tell(List<InstalledLyricsSkinRecord> next) => state = AsyncData(next);
}

Finder _button(String name) => find.byWidgetPredicate(
  (w) => w is KIconButton && w.tooltip == name,
  description: 'the button $name',
);

Finder _card(String name) => find.byWidgetPredicate(
  (w) => w is KSeekStyleCard && w.title == name,
  description: 'the card $name',
);

/// Scrolls the row to the card [name], which is built only near the screen.
Future<void> _reveal(WidgetTester tester, String name) async {
  final row = find.descendant(
    of: find.byType(KPreviewStrip<LyricsStyleChoice?>),
    matching: find.byType(Scrollable),
  );
  tester.state<ScrollableState>(row).position.jumpTo(0);
  await tester.pump();
  await tester.scrollUntilVisible(_card(name), 100, scrollable: row);
  await tester.ensureVisible(_card(name));
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, String name) async {
  await _reveal(tester, name);
  await tester.tap(_card(name));
  await tester.pumpAndSettle();
}

bool _selected(WidgetTester tester, String name) =>
    tester.widget<KSeekStyleCard>(_card(name)).selected;

void main() {
  testWidgets('without the lyrics part there is no store and no skin card', (
    tester,
  ) async {
    hideLyricsPart();
    await pumpSettings(
      tester,
      location: SettingsPaths.lyricsStyle,
      overrides: _noSkins,
    );
    expect(_button('Store'), findsNothing);
    expect(_card('Two-sided chat'), findsOneWidget);
  });

  testWidgets('with the lyrics part an installed skin is a card: a press '
      'uses it, and one that cannot be read says the list shows', (
    tester,
  ) async {
    const id = 'skin-00000000000000000000000000000001';
    final h = await pumpSettings(
      tester,
      location: SettingsPaths.lyricsStyle,
      scaffold: true,
      overrides: [
        ...SkinStoreFixture().overrides(),
        installedLyricsSkinsSourceProvider.overrideWith(_Skins.new),
      ],
    );
    await tester.tap(_button('Store'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<SkinStorePage>(find.byType(SkinStorePage)).part,
      'lyrics',
    );
    h.router.go(SettingsPaths.lyricsStyle);
    await tester.pumpAndSettle();
    await _tap(tester, 'Letters');
    expect(
      h.container.read(lyricsStyleChoiceProvider),
      const SkinLyricsStyle(id),
    );
    expect(find.text('Using Letters.'), findsOneWidget);
    expect(find.textContaining('show as a list'), findsNothing);

    // The row on the appearance page names the skin, not the chat under it.
    h.router.go(SettingsPaths.appearance);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Lyrics style'), 100);
    expect(find.text('Letters'), findsOneWidget);
    expect(find.text('Two-sided chat'), findsNothing);
    h.router.go(SettingsPaths.lyricsStyle);
    await tester.pumpAndSettle();

    (h.container.read(installedLyricsSkinsSourceProvider.notifier) as _Skins)
        .unreadable();
    await tester.pumpAndSettle();
    expect(find.text('Cannot be read · waiting'), findsOneWidget);
    expect(find.textContaining('show as a list'), findsOneWidget);
  });

  testWidgets('a scene whose pictures failed says it cannot be read', (
    tester,
  ) async {
    final scene = InstalledLyricsSkinRecord(
      installId: 'skin-00000000000000000000000000000001',
      name: 'Scene',
      spec: const LyricsSpec(
        kind: LyricsSkinKind.list,
        scene: (
          rest: 'assets/r.png',
          played: 'assets/p.png',
          tileHeight: 300,
          restTint: null,
        ),
      ),
      scene: LyricsSceneFiles('files', (_) async => null),
      readPreview: null,
      previewLight: null,
      previewDark: null,
      hasUpdate: false,
    );
    final h = await pumpSettings(
      tester,
      location: SettingsPaths.lyricsStyle,
      overrides: [
        installedLyricsSkinsSourceProvider.overrideWith(() => _Listed([scene])),
      ],
    );
    await h.container
        .read(lyricsStyleChoiceProvider.notifier)
        .set(SkinLyricsStyle(scene.installId));
    await tester.pumpAndSettle();
    expect(find.textContaining('show as a list'), findsNothing);
    h.container.read(lyricsSceneFailuresProvider.notifier).add('files');
    await tester.pumpAndSettle();
    expect(find.text('Cannot be read · waiting'), findsOneWidget);
    expect(find.textContaining('show as a list'), findsOneWidget);
  });

  testWidgets('a skin card reads its picture once while the list is told '
      'again', (tester) async {
    var reads = 0;
    const spec = LyricsSpec(kind: LyricsSkinKind.chat);
    // A new reader every time, as the source makes one.
    List<InstalledLyricsSkinRecord> listed() => [
      InstalledLyricsSkinRecord(
        installId: 'skin-00000000000000000000000000000001',
        name: 'Letters',
        spec: spec,
        readPreview: (_) async {
          reads++;
          return null;
        },
        previewLight: 'preview/light.png',
        previewDark: null,
        hasUpdate: false,
      ),
    ];
    final h = await pumpSettings(
      tester,
      location: SettingsPaths.lyricsStyle,
      scaffold: true,
      overrides: [
        installedLyricsSkinsSourceProvider.overrideWith(
          () => _Listed(listed()),
        ),
      ],
    );
    await _reveal(tester, 'Letters');
    await tester.pumpAndSettle();
    expect(reads, 1);
    (h.container.read(installedLyricsSkinsSourceProvider.notifier) as _Listed)
        .tell(listed());
    await tester.pumpAndSettle();
    expect(reads, 1);
  });

  for (final (where, location) in [
    ('row', SettingsPaths.lyricsStyle),
    ('see all', SettingsPaths.lyricsStyleAll),
  ]) {
    testWidgets('$where: the picture of a skin fills its 5:2 card, decoded at '
        'the size drawn', (tester) async {
      final png = (await tester.runAsync(() => _pngOf(1600, 640)))!;
      await pumpSettings(
        tester,
        location: location,
        size: const Size(1440, 1400),
        scaffold: true,
        overrides: [
          installedLyricsSkinsSourceProvider.overrideWith(
            () => _Listed([
              InstalledLyricsSkinRecord(
                installId: 'skin-00000000000000000000000000000001',
                name: 'Letters',
                spec: const LyricsSpec(kind: LyricsSkinKind.chat),
                readPreview: (_) async => png,
                previewLight: 'preview/light.png',
                previewDark: null,
                hasUpdate: false,
              ),
            ]),
          ),
        ],
      );
      tester.view.devicePixelRatio = 2;
      tester.view.physicalSize = const Size(2880, 2800);
      await tester.pumpAndSettle();
      if (location == SettingsPaths.lyricsStyle) {
        await _reveal(tester, 'Letters');
      }
      final card = tester.getSize(
        find.descendant(
          of: _card('Letters'),
          matching: find.byType(AspectRatio),
        ),
      );
      final image = find.descendant(
        of: _card('Letters'),
        matching: find.byType(Image),
      );
      expect(tester.getSize(image), card);
      final provider = tester.widget<Image>(image).image as ResizeImage;
      expect(provider.width, closeTo(card.width * 2, 2));
    });
  }

  testWidgets('a skin says its own words under the row, not those of the style '
      'it draws over', (tester) async {
    InstalledLyricsSkinRecord skin(int n, String name, String words) =>
        InstalledLyricsSkinRecord(
          installId: 'skin-0000000000000000000000000000000$n',
          name: name,
          description: words,
          spec: const LyricsSpec(kind: LyricsSkinKind.chat),
          readPreview: null,
          previewLight: null,
          previewDark: null,
          hasUpdate: false,
        );
    await pumpSettings(
      tester,
      location: SettingsPaths.lyricsStyle,
      scaffold: true,
      overrides: [
        installedLyricsSkinsSourceProvider.overrideWith(
          () => _Listed([
            skin(1, 'Letters', 'Ink on paper.'),
            skin(2, 'Notes', 'Chalk on a board.'),
          ]),
        ),
      ],
    );
    await _tap(tester, 'Letters');
    expect(find.text('Ink on paper.'), findsOneWidget);
    await _tap(tester, 'Notes');
    expect(find.text('Chalk on a board.'), findsOneWidget);
    expect(find.text('Ink on paper.'), findsNothing);
  });

  testWidgets('the appearance row names the style and opens its page', (
    tester,
  ) async {
    await pumpSettings(
      tester,
      location: SettingsPaths.appearance,
      overrides: _noSkins,
    );
    await tester.scrollUntilVisible(find.text('Lyrics style'), 100);
    expect(find.text('List'), findsOneWidget);
    await tester.ensureVisible(find.text('Lyrics style'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lyrics style'));
    await tester.pumpAndSettle();
    expect(find.byType(LyricsStylePage), findsOneWidget);
    expect(_selected(tester, 'List'), isTrue);
  });

  testWidgets('a card applies at once and Undo brings the style back', (
    tester,
  ) async {
    final h = await pumpSettings(
      tester,
      location: SettingsPaths.lyricsStyle,
      overrides: _noSkins,
      scaffold: true,
    );
    await _tap(tester, 'Two-sided chat');
    expect(
      h.container.read(lyricsStyleChoiceProvider),
      const BuiltinLyricsStyle(LyricsStyle.chat),
    );
    expect(_selected(tester, 'Two-sided chat'), isTrue);
    expect(find.text('Using Two-sided chat.'), findsOneWidget);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(
      h.container.read(lyricsStyleChoiceProvider),
      const BuiltinLyricsStyle(LyricsStyle.list),
    );
  });

  testWidgets('the reply switch shows for the chat style and keeps its value', (
    tester,
  ) async {
    final h = await pumpSettings(
      tester,
      location: SettingsPaths.lyricsStyle,
      overrides: _noSkins,
      scaffold: true,
      // The row, its switch and the shared rows.
      size: const Size(800, 1400),
    );
    const row = 'Translation as a reply';
    expect(find.text(row), findsNothing);
    // No switch of the style, no line over it.
    expect(_ownLine, findsNothing);
    await _tap(tester, 'Two-sided chat');
    await tester.ensureVisible(find.text(row));
    expect(_ownLine, findsOneWidget);
    expect(tester.getSize(_ownLine).height, 1);
    expect(
      tester.getBottomLeft(_ownLine).dy,
      lessThanOrEqualTo(tester.getTopLeft(find.text(row)).dy),
    );
    await tester.tap(find.text(row));
    await tester.pumpAndSettle();
    expect(h.container.read(lyricsChatReplyProvider), isTrue);
    await _tap(tester, 'List');
    expect(find.text(row), findsNothing);
    await _tap(tester, 'Two-sided chat');
    expect(h.container.read(lyricsChatReplyProvider), isTrue);
  });

  testWidgets('the hint switch shows where lines are typed, and a skin that '
      'aligns itself locks the alignment row', (tester) async {
    // Typed lines that leave the alignment to the style.
    const loose = LyricsSpec(
      kind: LyricsSkinKind.list,
      list: LyricsList(reveal: LyricsReveal.type),
    );
    InstalledLyricsSkinRecord skin(int n, String name, LyricsSpec spec) =>
        InstalledLyricsSkinRecord(
          installId: 'skin-0000000000000000000000000000000$n',
          name: name,
          spec: spec,
          readPreview: null,
          previewLight: null,
          previewDark: null,
          hasUpdate: false,
        );
    final h = await pumpSettings(
      tester,
      location: SettingsPaths.lyricsStyle,
      overrides: [
        installedLyricsSkinsSourceProvider.overrideWith(
          () => _Listed([
            skin(1, 'Typed', vietCodeSkin),
            skin(2, 'Loose', loose),
          ]),
        ),
      ],
      scaffold: true,
      // The row, its switch and the shared rows.
      size: const Size(1280, 1400),
    );
    await h.container
        .read(lyricsAlignProvider.notifier)
        .set(LyricsAlign.center);
    const row = 'Show what comes next';
    const ofSkin = 'This skin aligns the lyrics itself.';
    const ofStyle = 'This lyrics style always starts at the left.';
    expect(find.text(row), findsNothing);
    expect(find.text(ofSkin), findsNothing);

    await _tap(tester, 'Typed');
    expect(find.text(ofSkin), findsOneWidget);
    expect(find.text(ofStyle), findsNothing);
    await tester.ensureVisible(find.text(row));
    await tester.tap(find.text(row));
    await tester.pumpAndSettle();
    expect(h.container.read(lyricsHintProvider), isTrue);

    await _tap(tester, 'Loose');
    expect(find.text(row), findsOneWidget);
    expect(find.text(ofStyle), findsOneWidget);
    expect(find.text(ofSkin), findsNothing);

    await _tap(tester, 'List');
    expect(find.text(row), findsNothing);
    expect(find.text(ofSkin), findsNothing);
    expect(find.text(ofStyle), findsNothing);
    expect(h.container.read(lyricsAlignProvider), LyricsAlign.center);

    await _tap(tester, 'Game dialog');
    expect(find.text(row), findsOneWidget);
    expect(find.text(ofStyle), findsOneWidget);
  });

  testWidgets('a stored code style shows the list and is not written over', (
    tester,
  ) async {
    final store = MemorySettingsStore();
    await store.write('lyrics.style', 'code');
    final h = await pumpSettings(
      tester,
      location: SettingsPaths.lyricsStyle,
      overrides: _noSkins,
      scaffold: true,
      store: store,
    );
    expect(
      h.container.read(lyricsStyleChoiceProvider),
      const BuiltinLyricsStyle(LyricsStyle.list),
    );
    expect(_selected(tester, 'List'), isTrue);
    expect(_card('Code'), findsNothing);
    expect(store.read('lyrics.style'), 'code');
    expect(tester.takeException(), isNull);
  });

  testWidgets('the arrow keys choose a card', (tester) async {
    final h = await pumpSettings(
      tester,
      location: SettingsPaths.lyricsStyle,
      overrides: _noSkins,
      scaffold: true,
      size: const Size(1280, 800),
    );
    await tester.tap(_card('List'));
    for (var i = 0; i < 20; i++) {
      final focused = tester
          .widget<KSeekStyleCard>(_card('List'))
          .focusNode!
          .hasPrimaryFocus;
      if (focused) break;
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(
      h.container.read(lyricsStyleChoiceProvider),
      const BuiltinLyricsStyle(LyricsStyle.chat),
    );
  });

  testWidgets('the shared display rows sit under the style, the old lyrics '
      'locations lead here', (tester) async {
    final h = await pumpSettings(
      tester,
      location: '/settings/lyrics/style',
      overrides: _noSkins,
      size: const Size(400, 1400),
    );
    expect(find.byType(LyricsStylePage), findsOneWidget);
    for (final row in [
      'Lyrics alignment',
      'Lyrics text size',
      'Dim the lines not being sung',
    ]) {
      expect(find.text(row), findsOneWidget, reason: row);
    }
    h.router.go(SettingsPaths.lyrics);
    await tester.pumpAndSettle();
    expect(find.text('Japanese, Chinese and Korean lyrics'), findsOneWidget);
    expect(find.text('Lyrics text size'), findsNothing);
  });

  testWidgets('see all: a tap uses the style, comes back with it in view and '
      'Undo brings the old one back', (tester) async {
    final h = await pumpSettings(
      tester,
      location: SettingsPaths.lyricsStyle,
      overrides: _noSkins,
      scaffold: true,
    );
    await tester.tap(_button('See all'));
    await tester.pumpAndSettle();
    expect(find.text('All lyrics styles'), findsOneWidget);
    await tester.ensureVisible(_card('Game dialog'));
    await tester.tap(_card('Game dialog'));
    await tester.pumpAndSettle();
    expect(find.text('All lyrics styles'), findsNothing);
    expect(
      h.container.read(lyricsStyleChoiceProvider),
      const BuiltinLyricsStyle(LyricsStyle.dialog),
    );
    final card = tester.getRect(_card('Game dialog'));
    expect(card.left, greaterThanOrEqualTo(0));
    expect(card.right, lessThanOrEqualTo(400));
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(
      h.container.read(lyricsStyleChoiceProvider),
      const BuiltinLyricsStyle(LyricsStyle.list),
    );
  });

  testWidgets('see all: the chosen style only leads back', (tester) async {
    await pumpSettings(
      tester,
      location: SettingsPaths.lyricsStyleAll,
      overrides: _noSkins,
      scaffold: true,
    );
    await tester.tap(_card('List'));
    await tester.pumpAndSettle();
    expect(find.text('All lyrics styles'), findsNothing);
    expect(find.byType(LyricsStylePage), findsOneWidget);
    expect(find.textContaining('Using '), findsNothing);
  });

  testWidgets('a failed save is logged and nothing is thrown', (tester) async {
    final logged = <String>[];
    final sub = Logger.root.onRecord.listen((r) => logged.add(r.message));
    addTearDown(sub.cancel);
    await pumpSettings(
      tester,
      location: SettingsPaths.lyricsStyle,
      overrides: _noSkins,
      scaffold: true,
      store: _FailingStore(),
    );
    await tester.tap(_card('Two-sided chat'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(logged, contains(contains('saving the lyrics style failed')));
  });

  testWidgets('360 wide at 200 %: nothing overflows', (tester) async {
    await pumpSettings(
      tester,
      location: SettingsPaths.lyricsStyle,
      overrides: _noSkins,
      size: const Size(360, 800),
      textScale: 2,
      locale: const Locale('vi'),
    );
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -900));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
