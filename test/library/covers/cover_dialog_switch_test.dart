import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/library/state/covers/cover_dialog_options.dart';
import 'package:hilody/src/library/state/custom_cover_providers.dart';
import 'package:hilody/src/library/ui/covers/cover_dialog.dart';
import 'package:hilody/src/library/ui/covers/cover_frame_art.dart';
import 'package:hilody/src/library/ui/covers/cover_preview_frame.dart';
import 'package:hilody/src/library/ui/covers/pick_custom_cover.dart';
import 'package:hilody/src/platform/state/image_file_picker_provider.dart';
import 'package:hilody/src/playback/ui/track_cover.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/async_settle.dart';
import 'cover_test_support.dart';

final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
);

/// Switching rows frame by frame: the tint only fades its alpha and the
/// preview frame is never blank, and the desktop dialog insets its content.
void main() {
  late Directory dir;
  late FakeCoverController cover;
  late FakePicker picker;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('hilody_dlg_switch_');
    cover = FakeCoverController(dir);
    picker = FakePicker();
  });
  tearDown(() => dir.deleteSync(recursive: true));

  Future<void> open(WidgetTester tester, {required Size size}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    // Real (1 x 1) images, so the frame really decodes and paints them.
    for (final n in ['Alpha', 'Beta']) {
      File('${dir.path}/$n-thumb.jpg').writeAsBytesSync(_png);
    }
    final options = CoverDialogOptions(
      itemName: 'Mix',
      automaticCovers: const [],
      current: null,
      suggestions: [
        for (final n in ['Alpha', 'Beta'])
          CoverSuggestion(
            albumKey: n,
            title: n,
            year: null,
            thumb: File('${dir.path}/$n-thumb.jpg'),
            full: File('${dir.path}/$n-full.jpg'),
          ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          coverDialogOptionsProvider.overrideWith((ref, i) async => options),
          customCoverControllerProvider.overrideWithValue(cover),
          imageFilePickerProvider.overrideWithValue(picker),
        ],
        child: MaterialApp(
          theme: buildHilodyTheme(brightness: Brightness.light),
          locale: const Locale('vi'),
          localizationsDelegates: [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () =>
                    pickCustomCover(context, CustomCoverKind.artist, 'pl'),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  final scroller = find
      .descendant(
        of: find.byType(CoverDialog),
        matching: find.byType(Scrollable),
      )
      .first;

  Finder row(String title) => find.widgetWithText(SelectionRow, title);

  Future<void> reveal(WidgetTester tester, String title) async {
    await tester.scrollUntilVisible(row(title), 100, scrollable: scroller);
    await tester.pumpAndSettle();
    expect(row(title).hitTestable(), findsOneWidget);
  }

  /// The media card inside a row: its box is the visible tint.
  Finder card(String title) =>
      find.descendant(of: row(title), matching: find.byType(KMediaCard));

  Future<void> pickImage(WidgetTester tester) async {
    final image = pickedFile(dir, 'IMG.jpg');
    cover.sizes[image.file.path] = (w: 3024, h: 4032);
    picker.next = image;
    final f = find.byTooltip('Chọn ảnh từ máy…');
    await tester.scrollUntilVisible(f, 200, scrollable: scroller);
    expect(cover.previews, isEmpty);
    await tester.tap(f);
    await pumpUntil(
      tester,
      () => cover.previews.isNotEmpty,
      what: 'the picked image is read',
    );
    await tester.pumpAndSettle();
  }

  /// The fill painted behind [title]'s row.
  Color tint(WidgetTester tester, String title) {
    // The media row's frame is a Material whose colour is the tint.
    for (final m in tester.widgetList<Material>(
      find.descendant(of: row(title), matching: find.byType(Material)),
    )) {
      final c = m.color;
      if (c != null && c != Colors.transparent) return c;
    }
    fail('no tint under $title');
  }

  /// Taps [to] and samples every row's tint each 16 ms for 400 ms. A tint
  /// only fades alpha: its RGB stays the container colour, so it can never
  /// pass through grey or black, on the row losing the choice or the row
  /// gaining it.
  Future<void> expectCleanSwitch(
    WidgetTester tester,
    String to,
    List<String> rows,
  ) async {
    final container = Theme.of(tester.element(find.byType(Scaffold).first))
        .colorScheme
        .secondaryContainer;
    await tester.tap(row(to));
    for (var t = 0; t <= 400; t += 16) {
      for (final r in rows) {
        final c = tint(tester, r);
        final drift =
            (c.r - container.r).abs() +
            (c.g - container.g).abs() +
            (c.b - container.b).abs();
        expect(drift, lessThan(0.01), reason: '$r at ${t}ms drifted to grey');
      }
      await tester.pump(const Duration(milliseconds: 16));
    }
  }

  testWidgets('row switches never grey either row (auto, picked, album)', (
    tester,
  ) async {
    await open(tester, size: const Size(360, 800));
    await pickImage(tester);
    final rows = ['Tự động', 'IMG.jpg', 'Alpha'];
    await reveal(tester, 'Alpha');
    var switches = 0;
    for (final to in ['Tự động', 'IMG.jpg', 'Alpha', 'IMG.jpg', 'Tự động']) {
      await reveal(tester, to);
      switches++;
      await expectCleanSwitch(tester, to, rows);
    }
    expect(switches, 5, reason: 'every switch was sampled');
  });

  /// The picture layer of the preview frame and what is painted by it.
  ({RawImage? raw, double opacity}) frameImage(WidgetTester tester) {
    final raws = find.descendant(
      of: find.byType(CoverFrameArt),
      matching: find.byType(RawImage),
    );
    if (raws.evaluate().isEmpty) return (raw: null, opacity: 0);
    final fade = tester.widget<AnimatedOpacity>(
      find
          .ancestor(of: raws.first, matching: find.byType(AnimatedOpacity))
          .first,
    );
    return (raw: tester.widget<RawImage>(raws.first), opacity: fade.opacity);
  }

  /// One sample step of the "never dims" loops: lets real time pass (the real
  /// image decode ignores the fake clock), then a frame.
  Future<void> decode(WidgetTester tester) async {
    await tester.runAsync(
      // reuse-ok: test-real-sleep: negative-wait: each loop turn samples the frame again, to see no frame ever dims (a negative check per turn)
      () => Future<void>.delayed(const Duration(milliseconds: 15)),
    );
    await tester.pump(const Duration(milliseconds: 16));
  }

  /// Waits until the picture has decoded and finished its one fade-in. The
  /// real image decode ignores the fake clock; whichever bound (real time or
  /// the fake backstop) trips first fails the test.
  Future<void> untilPainted(WidgetTester tester) => pumpUntil(
    tester,
    () =>
        frameImage(tester).raw?.image != null &&
        frameImage(tester).opacity == 1,
    step: const Duration(milliseconds: 16),
    maxFake: const Duration(minutes: 30),
    what: 'the picture painted at full opacity',
  );

  testWidgets('switching between two images keeps one painted, undimmed', (
    tester,
  ) async {
    await open(tester, size: const Size(360, 800));
    expect(frameImage(tester).raw, isNull, reason: 'nothing painted yet');
    await reveal(tester, 'Alpha');
    await tester.tap(row('Alpha'));
    // First picture: wait until it has decoded and finished its one fade-in.
    await untilPainted(tester);
    expect(frameImage(tester).raw?.image, isNotNull, reason: 'Alpha painted');
    expect(frameImage(tester).opacity, 1);

    await reveal(tester, 'Beta');
    await tester.tap(row('Beta'));
    for (var t = 0; t < 20; t++) {
      final f = frameImage(tester);
      expect(f.raw?.image, isNotNull, reason: 'no image at frame $t');
      expect(f.opacity, 1, reason: 'dimmed at frame $t');
      await decode(tester);
    }
    expect(frameImage(tester).raw?.image, isNotNull);
  });

  testWidgets('a cached first image then an uncached one never dims', (
    tester,
  ) async {
    await open(tester, size: const Size(360, 800));
    // Warm the image cache with Alpha, then drop back to the automatic cover.
    expect(frameImage(tester).raw, isNull, reason: 'nothing painted yet');
    await reveal(tester, 'Alpha');
    await tester.tap(row('Alpha'));
    await untilPainted(tester);
    await reveal(tester, 'Tự động');
    await tester.tap(row('Tự động'));
    await tester.pumpAndSettle();
    // Alpha again: now it loads synchronously from the cache.
    await reveal(tester, 'Alpha');
    await tester.tap(row('Alpha'));
    await tester.pump();
    expect(frameImage(tester).raw?.image, isNotNull, reason: 'cached: sync');
    expect(frameImage(tester).opacity, 1);

    await reveal(tester, 'Beta');
    await tester.tap(row('Beta'));
    for (var t = 0; t < 20; t++) {
      final f = frameImage(tester);
      expect(f.raw?.image, isNotNull, reason: 'no image at frame $t');
      expect(f.opacity, 1, reason: 'dimmed at frame $t');
      await decode(tester);
    }
  });

  testWidgets('a suggestion shows centred, not at the picked image pan', (
    tester,
  ) async {
    await open(tester, size: const Size(360, 800));
    final image = pickedFile(dir, 'wide.jpg');
    cover.sizes[image.file.path] = (w: 4000, h: 2000);
    picker.next = image;
    await tester.scrollUntilVisible(
      find.byTooltip('Chọn ảnh từ máy…'),
      200,
      scrollable: scroller,
    );
    expect(cover.previews, isEmpty);
    await tester.tap(find.byTooltip('Chọn ảnh từ máy…'));
    await pumpUntil(
      tester,
      () => cover.previews.isNotEmpty,
      what: 'the picked image is read',
    );
    await tester.pumpAndSettle();
    await tester.drag(find.byType(CoverPreviewFrame), const Offset(-120, 0));
    await tester.pumpAndSettle();
    Alignment alignment() => tester
        .widget<Image>(
          find.descendant(
            of: find.byType(CoverFrameArt),
            matching: find.byType(Image),
          ),
        )
        .alignment
        .resolve(TextDirection.ltr);
    expect(alignment().x, isNot(0), reason: 'the picked image was panned');

    await reveal(tester, 'Alpha');
    await tester.tap(row('Alpha'));
    await tester.pumpAndSettle();
    expect(alignment(), Alignment.center);
  });

  testWidgets('desktop dialog insets rows and footer by 8, mobile does not', (
    tester,
  ) async {
    await open(tester, size: const Size(1280, 800));
    final dialog = tester.getRect(
      find.descendant(
        of: find.byType(Dialog),
        matching: find.byType(ScaffoldMessenger),
      ),
    );
    expect(
      tester.getRect(card('Tự động')).left - dialog.left,
      KSpace.x2,
      reason: 'rows are inset so the tint clears the dialog edge',
    );
    expect(dialog.right - tester.getRect(card('Tự động')).right, KSpace.x2);
    // The library row's own 8 dp side padding sits inside the 8 dp inset
    // (the cover is 16 dp from the edge, not 24: same row as the library).
    expect(
      tester
              .getRect(
                find.descendant(
                  of: row('Tự động'),
                  matching: find.byType(TrackCover),
                ),
              )
              .left -
          dialog.left,
      KSpace.x2 + KMediaCard.sidePadding,
    );
    expect(
      tester.getRect(find.text('Ảnh của nghệ sĩ ở mọi nơi')).left - dialog.left,
      greaterThanOrEqualTo(KSpace.x6),
    );
  });

  testWidgets('mobile sheet rows run to the screen edges', (tester) async {
    await open(tester, size: const Size(360, 800));
    final r = tester.getRect(card('Tự động'));
    expect((r.left, r.right), (0, 360));
  });
}
