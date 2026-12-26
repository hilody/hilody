import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart' show Scrollable, Size, debugPrint;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/lyrics/domain/online/lyrics_source.dart';
import 'package:hilody/src/lyrics/state/lyrics_settings.dart';
import 'package:hilody/src/lyrics/state/online/lyrics_sources_provider.dart';
import 'package:hilody/src/lyrics/state/online/streaming_lyrics_sources_provider.dart';
import 'package:hilody/src/router/state/router_provider.dart';
import 'package:hilody/src/screens/settings/state/appearance_settings.dart';
import 'package:hilody/src/screens/settings/ui/lyrics/lyrics_settings_page.dart';
import 'package:hilody/src/screens/settings/ui/lyrics/lyrics_sources_section.dart';
import 'package:logging/logging.dart';

import 'support/harness.dart';

/// Settings › Lời bài on the real app (Linux, desktop width): the "Tự tìm lời"
/// switch and the "Nguồn lời trực tuyến" block with no plugin (only the row
/// "Nguồn đang phát"), with sources (repo on, file off, one with a problem), the
/// `?section=sources` deep link and
/// the dark theme. The source list is a fixture (the installed-plugin store is
/// covered by unit tests); the page, switches and routing are the real ones.
/// Screenshots (PNG of the root layer) go to [_shots]. Asserts state, not pixels.
///
/// Run: `tool/integration_test.sh linux integration_test/lyrics_sources_settings_test.dart`

final _shots = Platform.environment['SHOT_DIR'] ?? '/tmp/hilody-it/shots';

class _FakeSources extends Notifier<List<LyricsSource>> {
  @override
  List<LyricsSource> build() => const [];
  void set(List<LyricsSource> v) => state = v;
}

final _fakeSources = NotifierProvider<_FakeSources, List<LyricsSource>>(
  _FakeSources.new,
);

Future<void> _shot(WidgetTester tester, String name) async {
  await tester.pump(const Duration(milliseconds: 600));
  await tester.pump(const Duration(milliseconds: 600));
  final view = RendererBinding.instance.renderViews.first;
  final layer = view.debugLayer as OffsetLayer;
  final image = await layer.toImage(Offset.zero & view.size);
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  try {
    final dir = Directory(_shots)..createSync(recursive: true);
    File('${dir.path}/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
  } on FileSystemException catch (e) {
    debugPrint('screenshot $name not saved: $e');
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('lyrics settings: online sources block', (tester) async {
    Logger.root.level = Level.WARNING;
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1400, 800);
    addTearDown(tester.view.reset);
    final semantics = tester.ensureSemantics();

    final app = await startHilody(
      tester,
      overrides: [
        lyricsSourcesLoadedProvider.overrideWithValue(true),
        streamingLyricsSourcesProvider.overrideWithValue(const {}),
        lyricsSourcesProvider.overrideWith((ref) => ref.watch(_fakeSources)),
      ],
    );
    final container = app.container;
    await container.read(appLanguageProvider.notifier).set(AppLanguage.vi);
    await container.read(themeChoiceProvider.notifier).set(ThemeChoice.light);
    await container.read(lyricsAutoSearchProvider.notifier).set(true);
    await tester.pump();

    AppLocalizations l10n() =>
        AppLocalizations.of(tester.element(find.byType(LyricsSettingsPage)));
    Future<void> go(String location) async {
      container.read(routerProvider).go(location);
      await app.pumpUntil(
        () => find.byType(LyricsSettingsPage).evaluate().isNotEmpty,
        what: 'the lyrics settings page',
      );
      await tester.pump(const Duration(seconds: 1));
    }

    // (a) no lyrics plugin: the row "Nguồn đang phát" is on, so the auto
    // search has a source and says nothing about "none on"
    await go('/settings/lyrics');
    expect(find.text(l10n().lyricsSettingsAutoFind), findsOneWidget);
    expect(
      find.textContaining(l10n().lyricsSettingsAutoFindNone),
      findsNothing,
    );
    await _shot(tester, 'a-no-plugin-top');
    await tester.scrollUntilVisible(
      find.text(l10n().lyricsSettingsAddSource),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text(l10n().lyricsSettingsSources), findsOneWidget);
    expect(find.text(l10n().lyricsSettingsPlayingSource), findsOneWidget);
    expect(find.text(l10n().lyricsSettingsPlayingSourceNone), findsOneWidget);
    expect(find.text(l10n().lyricsSettingsSourcesCount(1, 1)), findsOneWidget);
    await _shot(tester, 'a-no-plugin-sources');

    // (b) sources: repo on, repo on, file off, file on with a problem
    container.read(_fakeSources.notifier).set(const [
      LyricsSource(
        id: 'lrclib',
        name: 'LRCLIB',
        version: 1,
        origin: LyricsSourceOrigin.repo,
        enabled: true,
      ),
      LyricsSource(
        id: 'netease',
        name: 'NetEase',
        version: 4,
        origin: LyricsSourceOrigin.repo,
        enabled: true,
      ),
      LyricsSource(
        id: 'zing',
        name: 'ZingMP3',
        version: 3,
        origin: LyricsSourceOrigin.repo,
        enabled: false,
      ),
      LyricsSource(
        id: 'mxm',
        name: 'Musixmatch',
        version: 6,
        origin: LyricsSourceOrigin.file,
        enabled: false,
        problem: SourceProblem.needsConfig,
      ),
    ]);
    await go('/settings/lyrics');
    expect(
      find.textContaining(l10n().lyricsSettingsAutoFindNone),
      findsNothing,
    );
    await tester.scrollUntilVisible(
      find.text(l10n().lyricsSettingsAddSource),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text(l10n().lyricsSettingsPlayingSource), findsOneWidget);
    // The row, LRCLIB and NetEase are on: 3 of the 5 rows.
    expect(find.text(l10n().lyricsSettingsSourcesCount(3, 5)), findsOneWidget);
    expect(find.text('LRCLIB'), findsOneWidget);
    expect(find.text(l10n().lyricsSettingsSourceRepo(1)), findsOneWidget);
    expect(
      find.text(
        l10n().lyricsSettingsSourceOff(l10n().lyricsSettingsSourceFile(6)),
      ),
      findsOneWidget,
    );
    expect(find.text(l10n().lyricsSettingsSourceNeedsConfig), findsOneWidget);
    await _shot(tester, 'b-sources');

    // (c) deep link scrolls to the block
    await go('/settings/lyrics?section=sources');
    await app.pumpUntil(
      () =>
          find.byType(LyricsSourcesSection).hitTestable().evaluate().isNotEmpty,
      what: 'the sources block scrolled into view',
      timeout: const Duration(seconds: 10),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await _shot(tester, 'c-focus-sources-pulse');

    // (d) dark theme
    await container.read(themeChoiceProvider.notifier).set(ThemeChoice.dark);
    await tester.pump();
    await _shot(tester, 'd-dark-sources');

    semantics.dispose();
  });
}
