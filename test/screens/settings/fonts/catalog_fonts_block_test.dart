import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/fonts/data/font_downloader.dart';
import 'package:hilody/src/fonts/data/font_registrar.dart';
import 'package:hilody/src/fonts/data/font_storage.dart';
import 'package:hilody/src/fonts/domain/app_font.dart';
import 'package:hilody/src/fonts/domain/font_catalog.dart';
import 'package:hilody/src/fonts/state/font_downloads.dart';
import 'package:hilody/src/fonts/state/font_providers.dart';
import 'package:hilody/src/fonts/state/installed_catalog_fonts.dart';
import 'package:hilody/src/foundation/async/cancel_token.dart';
import 'package:hilody/src/foundation/async/download_progress.dart';
import 'package:hilody/src/plugins/data/net/fetcher.dart';
import 'package:hilody/src/screens/settings/settings_routes.dart';
import 'package:hilody/src/screens/settings/ui/appearance/fonts/builtin_fonts_block.dart'
    show fontSampleText;
import 'package:hilody/src/screens/settings/ui/appearance/fonts/font_choice_row.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../support/settings_host.dart';
import '../../../support/test_app_paths.dart';

/// Finishes (or fails) a download when the test says so, then leaves the font
/// on disk like the real one.
class _FakeDownloader extends FontDownloader {
  _FakeDownloader(FontStorage storage)
    : _storage = storage,
      super(
        fetcher: HttpFetcher(),
        storage: storage,
        registrar: FontRegistrar(registrar: (_, _) async {}),
      );

  final FontStorage _storage;
  Completer<void> gate = Completer<void>();
  Object? error;
  final started = <String>[];
  void Function(DownloadProgress)? report;

  @override
  Future<void> download(
    CatalogFont font, {
    CancelToken? cancel,
    void Function(DownloadProgress)? onProgress,
  }) async {
    started.add(font.id);
    report = onProgress;
    cancel?.listen(() {
      gate.completeError(const FontDownloadException('cancelled'));
    });
    await gate.future;
    final e = error;
    if (e != null) throw e;
    final dir = _storage.fontDir(font.asAppFont.kind, font.id)
      ..createSync(recursive: true);
    File('${dir.path}/a.ttf').writeAsBytesSync([1]);
  }
}

/// Loads nothing: real file reads never finish under the test's fake clock.
class _InstantRegistrar extends FontRegistrar {
  @override
  Future<void> ensureLoaded(AppFont font, FontStorage storage) =>
      Future.value();
}

void main() {
  late Directory tmp;
  late FontStorage storage;
  late _FakeDownloader downloader;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('catalog_block');
    storage = FontStorage(TestAppPaths.single(tmp));
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  void install(String id) {
    final dir = storage.fontDir(AppFontKind.catalog, id)
      ..createSync(recursive: true);
    File('${dir.path}/a.ttf').writeAsBytesSync([1]);
  }

  Future<SettingsHarness> pump(
    WidgetTester tester, {
    Widget home = const SizedBox.shrink(),
    double width = 400,
    double textScale = 1,
    Locale locale = const Locale('en'),
  }) {
    // Made here, inside the test body: a completer from setUp would not run
    // under the test's fake clock.
    downloader = _FakeDownloader(storage);
    return pumpSettings(
      tester,
      location: SettingsPaths.fonts,
      size: Size(width, 2400),
      textScale: textScale,
      locale: locale,
      scaffold: true,
      home: home,
      overrides: [
        fontStorageProvider.overrideWithValue(storage),
        fontLoaderProvider.overrideWithValue(_InstantRegistrar()),
        fontDownloaderProvider.overrideWithValue(downloader),
      ],
    );
  }

  Finder row(String name) =>
      find.ancestor(of: find.text(name), matching: find.byType(FontChoiceRow));
  Finder inRow(String name, Finder f) =>
      find.descendant(of: row(name), matching: f);
  Finder button(String tooltip) =>
      find.byWidgetPredicate((w) => w is KIconButton && w.tooltip == tooltip);
  Finder cancel(String name) => button('Cancel download of $name');
  Finder download(String name) => button('Download $name');
  Finder delete(String name) => button('Delete $name');

  testWidgets('downloaded fonts come first, then the rest in catalog order', (
    tester,
  ) async {
    install('lexend');
    install('roboto');
    await pump(tester);
    final names = [
      for (final f in tester.widgetList<FontChoiceRow>(
        find.byType(FontChoiceRow),
      ))
        f.title,
    ].skip(3).toList();
    expect(names, [
      'Roboto',
      'Lexend',
      'Be Vietnam Pro',
      'Plus Jakarta Sans',
      'Lora',
      'Fira Sans',
      'JetBrains Mono',
    ]);
    expect(find.text('Online fonts'), findsOneWidget);
  });

  testWidgets('trailing states: size and download, delete, nothing for tap', (
    tester,
  ) async {
    install('lora');
    await pump(tester);
    expect(inRow('Be Vietnam Pro', find.text('160 KB')), findsOneWidget);
    expect(download('Be Vietnam Pro'), findsOneWidget);
    expect(delete('Be Vietnam Pro'), findsNothing);
    expect(delete('Lora'), findsOneWidget);
    expect(download('Lora'), findsNothing);
    // A font that is not downloaded does nothing when its row is tapped.
    await tester.tap(find.text('Fira Sans'));
    await tester.pumpAndSettle();
    expect(downloader.started, isEmpty);
    expect(find.text('Font changed'), findsNothing);
  });

  testWidgets('a font not yet downloaded shows its size, not a sample', (
    tester,
  ) async {
    install('lora');
    await pump(tester);
    expect(inRow('Fira Sans', find.text(fontSampleText)), findsNothing);
    expect(inRow('Lora', find.text(fontSampleText)), findsOneWidget);
  });

  for (final (shell, width) in [('mobile', 600.0), ('desktop', 1400.0)]) {
    testWidgets('a row keeps its height through every state on $shell', (
      tester,
    ) async {
      await pump(tester, width: width);
      final heights = <double>[];
      void measure() => heights.add(tester.getSize(row('Lora')).height);
      measure();
      await tester.tap(download('Lora'));
      await tester.pump();
      measure();
      downloader.report!(const DownloadProgress.downloading(42, 100));
      await tester.pump();
      measure();
      downloader.gate.complete();
      await tester.pumpAndSettle();
      expect(delete('Lora'), findsOneWidget);
      measure();
      expect(heights.toSet(), hasLength(1), reason: '$heights');
    });
  }

  testWidgets('a download shows its percentage and can be cancelled', (
    tester,
  ) async {
    final h = await pump(tester);
    await tester.tap(download('Lora'));
    await tester.pump();
    downloader.report!(const DownloadProgress.downloading(42 * 1024, 102400));
    await tester.pump();
    expect(inRow('Lora', find.textContaining('42 %')), findsOneWidget);
    expect(cancel('Lora'), findsOneWidget);
    await tester.tap(cancel('Lora'));
    await tester.pumpAndSettle();
    expect(download('Lora'), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
    expect(find.textContaining('Download failed'), findsNothing);
    expect(h.container.read(fontDownloadsProvider).running, isEmpty);
  });

  testWidgets('a running download is still there after leaving the page', (
    tester,
  ) async {
    final h = await pump(tester);
    await tester.tap(download('Lora'));
    await tester.pump();
    h.router.go('/');
    await tester.pumpAndSettle();
    downloader.report!(const DownloadProgress.downloading(1, 2));
    h.router.go(SettingsPaths.fonts);
    // The ring never settles while its value is unknown; pump past the route.
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(inRow('Lora', find.textContaining('50 %')), findsOneWidget);
    expect(cancel('Lora'), findsOneWidget);
    downloader.gate.complete();
    await tester.pumpAndSettle();
  });

  testWidgets('a failed row shows the error and retries', (tester) async {
    await pump(tester);
    downloader.error = const FontDownloadException('network');
    await tester.tap(download('Lora'));
    await tester.pump();
    downloader.gate.complete();
    await tester.pumpAndSettle();
    final failed = inRow('Lora', find.textContaining('Download failed'));
    expect(failed, findsOneWidget);
    expect(
      tester.widget<Text>(failed).style?.color,
      Theme.of(tester.element(failed)).colorScheme.error,
    );
    expect(tester.getSemantics(failed), isSemantics(isLiveRegion: true));
    expect(
      tester.widget<KIconButton>(button('Try again: Lora')).icon,
      KIcons.refresh,
    );
    downloader
      ..error = null
      ..gate = Completer<void>();
    await tester.tap(button('Try again: Lora'));
    await tester.pump();
    expect(downloader.started, ['lora', 'lora']);
    expect(find.textContaining('Download failed'), findsNothing);
    downloader.gate.complete();
    await tester.pumpAndSettle();
    expect(delete('Lora'), findsOneWidget);
  });

  testWidgets('keyboard focus stays on the button when the row moves up', (
    tester,
  ) async {
    await pump(tester);
    bool focused(Finder f) => Focus.of(
      tester.element(
        find.descendant(of: f, matching: find.byType(ExcludeSemantics)).last,
      ),
    ).hasPrimaryFocus;
    Focus.of(
      tester.element(
        find
            .descendant(
              of: download('Lora'),
              matching: find.byType(ExcludeSemantics),
            )
            .last,
      ),
    ).requestFocus();
    await tester.pump();
    expect(focused(download('Lora')), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    downloader.gate.complete();
    await tester.pumpAndSettle();
    expect(focused(delete('Lora')), isTrue);
  });

  testWidgets('keyboard focus stays on its row when another moves above', (
    tester,
  ) async {
    install('lora');
    final h = await pump(tester);
    FocusNode node() => Focus.of(tester.element(find.text('Lora')));
    node().requestFocus();
    await tester.pump();
    final done = h.container
        .read(fontDownloadsProvider.notifier)
        .download(catalogFontById('roboto')!);
    await tester.pump();
    downloader.gate.complete();
    await tester.pumpAndSettle();
    await done;
    expect(node().hasPrimaryFocus, isTrue);
  });

  testWidgets('every state fits at 200 % text', (tester) async {
    await pump(tester, width: 360, textScale: 2);
    await tester.tap(download('Lora'));
    await tester.pump();
    downloader.report!(const DownloadProgress.downloading(42 * 1024, 102400));
    await tester.pump();
    expect(tester.takeException(), isNull);
    downloader.error = const FontDownloadException('network');
    downloader.gate.complete();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  for (final code in ['en', 'vi']) {
    testWidgets('the whole status shows at 320 px and 200 % text ($code)', (
      tester,
    ) async {
      await pump(tester, width: 320, textScale: 2, locale: Locale(code));
      await tester.tap(
        find.descendant(
          of: row('Lora'),
          matching: find.byType(KDownloadButton),
        ),
      );
      await tester.pump();
      downloader.report!(const DownloadProgress.downloading(42 * 1024, 102400));
      await tester.pump();
      final status = inRow('Lora', find.textContaining('42 / 100 KB'));
      expect(status, findsOneWidget);
      final paragraph = tester.renderObject<RenderParagraph>(
        find.descendant(of: status, matching: find.byType(RichText)),
      );
      expect(paragraph.didExceedMaxLines, isFalse);
      expect(tester.takeException(), isNull);
      downloader.gate.complete();
      await tester.pumpAndSettle();
    });
  }

  testWidgets('closing the app while installing says nothing', (tester) async {
    await pump(tester);
    await tester.tap(download('Lora'));
    await tester.pump();
    downloader.report!(const DownloadProgress.installing());
    await tester.pumpWidget(const SizedBox.shrink());
    downloader.gate.complete();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('download shows a ring, then the delete button and a note', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final h = await pump(tester);
    await tester.tap(download('Lora'));
    await tester.pump();
    expect(
      find.bySemanticsLabel(RegExp('Cancel download of Lora')),
      findsOneWidget,
    );
    semantics.dispose();
    expect(download('Lora'), findsNothing);
    expect(h.container.read(fontDownloadsProvider).running.keys, ['lora']);
    downloader.gate.complete();
    await tester.pump();
    await tester.pump();
    await tester.pumpAndSettle();
    expect(find.text('Font downloaded'), findsOneWidget);
    expect(delete('Lora'), findsOneWidget);
    expect(h.container.read(activeFontIdProvider), 'nunito');
    expect(h.container.read(fontDownloadsProvider).running, isEmpty);
  });

  testWidgets('a failed download says so and can be tried again', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await pump(tester);
    downloader.error = const FontDownloadException('network');
    await tester.tap(download('Lora'));
    await tester.pump();
    downloader.gate.complete();
    await tester.pumpAndSettle();
    expect(
      find.text(
        "Couldn't download the font Lora. Check your connection and try again.",
      ),
      findsOneWidget,
    );
    expect(button('Try again: Lora'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('Cancel download of ')), findsNothing);
    semantics.dispose();
  });

  testWidgets('a second tap on the button while downloading is ignored', (
    tester,
  ) async {
    final h = await pump(tester);
    await tester.tap(download('Lora'));
    await tester.pump();
    final result = await h.container
        .read(fontDownloadsProvider.notifier)
        .download(catalogFontById('lora')!);
    expect(result, FontDownloadResult.ignored);
    expect(downloader.started, ['lora']);
    downloader.gate.complete();
    await tester.pumpAndSettle();
  });

  testWidgets('a download that ends after the page closed still tells', (
    tester,
  ) async {
    final h = await pump(tester);
    await tester.tap(download('Lora'));
    await tester.pump();
    h.router.go('/');
    await tester.pumpAndSettle();
    downloader.gate.complete();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Font downloaded'), findsOneWidget);
    expect(h.container.read(installedCatalogFontsProvider), {'lora'});
  });

  testWidgets(
    'delete is immediate, says so, and the font can be fetched again',
    (tester) async {
      install('lora');
      final h = await pump(tester);
      await tester.tap(delete('Lora'));
      await tester.pumpAndSettle();
      expect(
        find.text('Font deleted (you can download it again)'),
        findsOneWidget,
      );
      expect(download('Lora'), findsOneWidget);
      expect(storage.installedCatalogIds(), isEmpty);
      expect(h.container.read(installedCatalogFontsProvider), isEmpty);
    },
  );

  testWidgets('a delete that fails on disk shows no success note', (
    tester,
  ) async {
    install('lora');
    final h = await pump(tester);
    final dir = storage.fontDir(AppFontKind.catalog, 'lora');
    Process.runSync('chmod', ['555', dir.path]);
    addTearDown(() => Process.runSync('chmod', ['755', dir.path]));
    await tester.tap(delete('Lora'));
    await tester.pumpAndSettle();
    expect(find.text('Font deleted (you can download it again)'), findsNothing);
    expect(h.container.read(installedCatalogFontsProvider), {'lora'});
    expect(find.text("Couldn't delete the font Lora"), findsOneWidget);
  }, skip: Process.runSync('id', ['-u']).stdout.toString().trim() == '0');

  testWidgets('the active font has no delete and the state layer refuses it', (
    tester,
  ) async {
    install('lora');
    final h = await pump(tester);
    await h.store.write('app.font', 'lora');
    await tester.pumpAndSettle();
    expect(delete('Lora'), findsNothing);
    expect(
      () => h.container
          .read(installedCatalogFontsProvider.notifier)
          .delete('lora'),
      throwsStateError,
    );
    expect(storage.installedCatalogIds(), {'lora'});
  });

  testWidgets('delete is refused for a font that is downloading', (
    tester,
  ) async {
    final h = await pump(tester);
    await tester.tap(download('Lora'));
    await tester.pump();
    expect(
      () => h.container
          .read(installedCatalogFontsProvider.notifier)
          .delete('lora'),
      throwsStateError,
    );
    downloader.gate.complete();
    await tester.pumpAndSettle();
  });

  testWidgets('tapping a downloaded font uses it', (tester) async {
    install('lora');
    final h = await pump(tester);
    await tester.tap(find.text('Lora'));
    await tester.pumpAndSettle();
    expect(h.container.read(activeFontIdProvider), 'lora');
    expect(find.text('Font changed'), findsOneWidget);
  });
}
