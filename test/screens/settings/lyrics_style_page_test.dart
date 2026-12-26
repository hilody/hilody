import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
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

import '../../plugins/fixtures/lyrics_parts.dart';
import '../../support/memory_settings_store.dart';
import '../skins/support/skin_store_fixtures.dart';
import 'support/settings_host.dart';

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

Finder _card(String name) => find.byWidgetPredicate(
  (w) => w is KSeekStyleCard && w.title == name,
  description: 'the card $name',
);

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
    expect(find.text('Store'), findsNothing);
    expect(find.text('Built in'), findsOneWidget);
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
    await tester.tap(find.text('Store'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<SkinStorePage>(find.byType(SkinStorePage)).part,
      'lyrics',
    );
    h.router.go(SettingsPaths.lyricsStyle);
    await tester.pumpAndSettle();
    await tester.tap(_card('Letters'));
    await tester.pumpAndSettle();
    expect(
      h.container.read(lyricsStyleChoiceProvider),
      const SkinLyricsStyle(id),
    );
    expect(find.text('Using Letters.'), findsOneWidget);
    expect(find.textContaining('show as a list'), findsNothing);

    // The row on the lyrics page names the skin, not the chat under it.
    h.router.go(SettingsPaths.lyrics);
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
        kind: LyricsSkinKind.scene,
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
    expect(reads, 1);
    (h.container.read(installedLyricsSkinsSourceProvider.notifier) as _Listed)
        .tell(listed());
    await tester.pumpAndSettle();
    expect(reads, 1);
  });

  testWidgets('the lyrics row names the style and opens its page', (
    tester,
  ) async {
    await pumpSettings(
      tester,
      location: SettingsPaths.lyrics,
      overrides: _noSkins,
    );
    await tester.scrollUntilVisible(find.text('Lyrics style'), 100);
    expect(find.text('List'), findsOneWidget);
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
    await tester.tap(_card('Two-sided chat'));
    await tester.pumpAndSettle();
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
      // Every card and the switch under them.
      size: const Size(800, 1400),
    );
    const row = 'Translation as a reply';
    expect(find.text(row), findsNothing);
    await tester.tap(_card('Two-sided chat'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text(row));
    await tester.tap(find.text(row));
    await tester.pumpAndSettle();
    expect(h.container.read(lyricsChatReplyProvider), isTrue);
    await tester.ensureVisible(_card('List'));
    await tester.tap(_card('List'));
    await tester.pumpAndSettle();
    expect(find.text(row), findsNothing);
    await tester.tap(_card('Two-sided chat'));
    await tester.pumpAndSettle();
    expect(h.container.read(lyricsChatReplyProvider), isTrue);
  });

  testWidgets('the hint switch shows for the styles that type their lines', (
    tester,
  ) async {
    final h = await pumpSettings(
      tester,
      location: SettingsPaths.lyricsStyle,
      overrides: _noSkins,
      scaffold: true,
      // Every card and the switch under them.
      size: const Size(800, 1400),
    );
    const row = 'Show what comes next';
    expect(find.text(row), findsNothing);
    await tester.ensureVisible(_card('Code'));
    await tester.tap(_card('Code'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text(row));
    await tester.tap(find.text(row));
    await tester.pumpAndSettle();
    expect(h.container.read(lyricsHintProvider), isTrue);
    await tester.ensureVisible(_card('List'));
    await tester.tap(_card('List'));
    await tester.pumpAndSettle();
    expect(find.text(row), findsNothing);
    await tester.ensureVisible(_card('Game dialog'));
    await tester.tap(_card('Game dialog'));
    await tester.pumpAndSettle();
    expect(find.text(row), findsOneWidget);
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
