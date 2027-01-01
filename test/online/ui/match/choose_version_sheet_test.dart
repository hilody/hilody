import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart' show ProviderScope;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/media/domain/track_info.dart';
import 'package:hilody/src/online/domain/failure/online_failure.dart';
import 'package:hilody/src/online/domain/match/play_candidate.dart';
import 'package:hilody/src/online/domain/match/play_result.dart';
import 'package:hilody/src/online/ui/match/choose_version_sheet.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'match_ui_support.dart';

void main() {
  late FakeMatcher matcher;
  PlayVersion? picked;

  setUp(() {
    matcher = FakeMatcher();
    picked = null;
  });

  Future<void> open(
    WidgetTester tester, {
    bool change = false,
    List<String> sources = const ['yt'],
    List<PlayMatch<PlayVersion>> versions = const [],
    Map<String, OnlineFailure> failed = const {},
    bool Function(PlayVersion version)? isCurrent,
    double width = 412,
    double textScale = 1,
  }) async {
    tester.view.physicalSize = Size(width, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        // No automatic retry of a failed read: its timer outlives the test.
        retry: (_, _) => null,
        overrides: matchOverrides(
          matcher,
          FakePlaybackCommands(),
          sources: sources,
        ),
        child: MaterialApp(
          theme: buildHilodyTheme(brightness: Brightness.light),
          locale: const Locale('vi'),
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(textScale),
              disableAnimations: true,
            ),
            child: child!,
          ),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async => picked = await showChooseVersionSheet(
                  context,
                  wanted: wantedSong,
                  change: change,
                  versions: versions,
                  failed: failed,
                  isCurrent: isCurrent,
                ),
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

  testWidgets('what the lookup found, in two groups, without asking', (
    tester,
  ) async {
    final close = version('yt', 'Hello', ms: 201000);
    final live = version('yt', 'Hello (Live)', ms: 250000);
    await open(tester, versions: [close, live]);
    expect(matcher.asked, isEmpty);
    final header = tester.getTopLeft(find.text('Có thể là bản khác')).dy;
    expect(tester.getTopLeft(find.text('Hello')).dy, lessThan(header));
    expect(
      tester.getTopLeft(find.text('Hello (Live)')).dy,
      greaterThan(header),
    );
    await tester.tap(find.text('Hello (Live)'));
    await tester.pumpAndSettle();
    expect(picked, same(live.item));
  });

  // As "Đổi bản" tells it for a remembered Library row.
  bool inUse(PlayVersion v) =>
      v is LibraryVersion && v.info.id == const TrackId(3);

  testWidgets('a saved online song and its source are one row, in use once', (
    tester,
  ) async {
    final found = version('yt', 'Hello', ms: 201000);
    final row = saved(found, sure: false);
    matcher.library = [row];
    matcher.answers['yt'] = (versions: [found], failure: null);
    await open(tester, change: true, isCurrent: inUse);
    expect(find.text('Hello'), findsOneWidget);
    expect(find.textContaining('Đang dùng · YouTube'), findsOneWidget);
    expect(find.textContaining('Thư viện'), findsNothing);
    // The source is sure of it, whatever the Library's words say.
    expect(find.text('Có thể là bản khác'), findsNothing);
    await tester.tap(find.text('Hello'));
    await tester.pumpAndSettle();
    expect(picked, same(row.item));
  });

  testWidgets('a late source answer joins the row already shown', (
    tester,
  ) async {
    final found = version('yt', 'Hello', ms: 201000);
    matcher.library = [saved(found)];
    await open(tester, sources: ['yt'], change: true);
    expect(find.textContaining('YouTube · 3:21'), findsOneWidget);
    // From the sheet's title: the sheet itself shrinks with the spinner gone.
    double at() =>
        tester.getTopLeft(find.text('Hello')).dy -
        tester.getTopLeft(find.text('Đổi bản')).dy;
    final before = at();
    matcher.late['yt']!.complete((versions: [found], failure: null));
    await tester.pumpAndSettle();
    expect(find.text('Hello'), findsOneWidget);
    expect(at(), before);
    await tester.tap(find.text('Hello'));
    await tester.pumpAndSettle();
    expect(picked, same(found.item));
  });

  testWidgets('a failed source keeps the saved row', (tester) async {
    final row = saved(version('yt', 'Hello', ms: 201000));
    matcher.library = [row];
    matcher.answers['yt'] = (
      versions: const [],
      failure: const OnlineFailure(OnlineFailureKind.server),
    );
    await open(tester, change: true);
    expect(find.textContaining('YouTube · 3:21'), findsOneWidget);
    await tester.tap(find.text('Hello'));
    await tester.pumpAndSettle();
    expect(picked, same(row.item));
  });

  testWidgets('a file on the device stays a Library row of its own', (
    tester,
  ) async {
    final found = version('yt', 'Hello', ms: 201000);
    matcher.library = [
      PlayMatch<PlayVersion>(
        const LibraryVersion(
          TrackInfo(
            id: TrackId(4),
            title: 'Hello',
            artist: 'Adele',
            durationMs: 201000,
            status: TrackAvailability.present,
            relPath: 'hello.mp3',
          ),
        ),
        sure: true,
        sameSong: true,
        match: found.match,
      ),
    ];
    matcher.answers['yt'] = (versions: [found], failure: null);
    await open(tester, change: true);
    expect(find.text('Hello'), findsNWidgets(2));
    expect(find.textContaining('Thư viện · 3:21'), findsOneWidget);
  });

  testWidgets('retry asks the failed source alone', (tester) async {
    await open(
      tester,
      sources: ['yt', 'au'],
      versions: [version('yt', 'Hello', ms: 260000)],
      failed: const {'yt': OnlineFailure(OnlineFailureKind.server)},
    );
    expect(find.text('YouTube không trả lời'), findsOneWidget);
    matcher.answers['yt'] = (versions: const [], failure: null);
    await tester.tap(find.text('Thử lại'));
    await tester.pumpAndSettle();
    expect(matcher.asked, [('yt', null)]);
    expect(find.text('YouTube không trả lời'), findsNothing);
  });

  testWidgets('change asks every source, three at a time', (tester) async {
    await open(tester, change: true, sources: ['a', 'b', 'c', 'd']);
    expect(find.text('Đổi bản'), findsOneWidget);
    expect(matcher.libraryQueries, [null]);
    expect([for (final a in matcher.asked) a.$1], ['a', 'b', 'c']);
    // Closing stops what runs.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(
      [for (final c in matcher.cancels) c!.isCancelled],
      [true, true, true],
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('other words ask everyone again', (tester) async {
    matcher.answers['yt'] = (versions: const [], failure: null);
    await open(tester);
    await tester.enterText(find.byType(TextField), 'hello remix');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(matcher.asked, [('yt', 'hello remix')]);
    expect(matcher.libraryQueries, ['hello remix']);
  });

  testWidgets('only failed sources: nothing to pick, and not "none"', (
    tester,
  ) async {
    await open(
      tester,
      failed: const {'yt': OnlineFailure(OnlineFailureKind.server)},
    );
    expect(find.text('YouTube không trả lời'), findsOneWidget);
    expect(find.textContaining('Bạn chọn một bản'), findsNothing);
    expect(find.text('Không thấy bản phát được nào.'), findsNothing);
  });

  testWidgets('searching without new words keeps the lookup\'s own', (
    tester,
  ) async {
    matcher.answers['yt'] = (versions: const [], failure: null);
    await open(tester);
    await tester.tap(
      find.byWidgetPredicate(
        (w) => w is KIconButton && w.tooltip == 'Tìm bản khác',
      ),
    );
    await tester.pumpAndSettle();
    expect(matcher.asked, [('yt', null)]);
  });

  testWidgets('more than 3 seconds off is marked', (tester) async {
    await open(
      tester,
      versions: [
        version('yt', 'Hello', ms: 201000),
        version('yt', 'Hello (Live)', ms: 260000),
      ],
    );
    final styles = <String, TextStyle?>{};
    for (final text in tester.widgetList<Text>(find.byType(Text))) {
      text.textSpan?.visitChildren((span) {
        if (span is TextSpan) styles[span.text ?? ''] = span.style;
        return true;
      });
    }
    final error = Theme.of(tester.element(find.text('Hello')))
        .colorScheme
        .error;
    expect(styles, contains(' · +1 s'));
    expect(styles[' · +1 s'], isNull);
    expect(styles[' · +60 s']?.color, error);
  });

  testWidgets('desktop: the arrows go into the list and back, Enter picks', (
    tester,
  ) async {
    final first = version('yt', 'Hello', ms: 201000);
    final second = version('yt', 'Hello (Live)', ms: 250000);
    Future<void> press(LogicalKeyboardKey key) async {
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
    }

    bool inField() => tester
        .widget<EditableText>(find.byType(EditableText))
        .focusNode
        .hasFocus;

    await open(tester, width: 1400, versions: [first, second]);
    expect(inField(), isTrue);
    await press(LogicalKeyboardKey.arrowDown);
    expect(inField(), isFalse);
    await press(LogicalKeyboardKey.arrowUp);
    expect(inField(), isTrue);
    await press(LogicalKeyboardKey.arrowDown);
    await press(LogicalKeyboardKey.enter);
    expect(picked, same(first.item));

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await press(LogicalKeyboardKey.arrowDown);
    await press(LogicalKeyboardKey.arrowDown);
    await press(LogicalKeyboardKey.enter);
    expect(picked, same(second.item));
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  testWidgets('nothing found offers another source', (tester) async {
    await open(tester);
    expect(find.text('Không thấy bản phát được nào.'), findsOneWidget);
    expect(find.text('Thêm nguồn nhạc'), findsOneWidget);
  });

  testWidgets('another take says why; the search button is in the field', (
    tester,
  ) async {
    await open(
      tester,
      versions: [
        version('yt', 'Hello (Live)', ms: 250000),
        version('yt', 'Hello (Karaoke Version)'),
      ],
    );
    expect(find.textContaining('· Bản live'), findsOneWidget);
    expect(find.textContaining('· Karaoke'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(KFilterField),
        matching: find.byWidgetPredicate(
          (w) => w is KIconButton && w.tooltip == 'Tìm bản khác',
        ),
      ),
      findsOneWidget,
    );
    expect(find.byIcon(KIcons.search), findsOneWidget);
  });

  testWidgets('Esc clears the words before it closes the sheet', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(find.byType(TextField));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Chọn bản'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Chọn bản'), findsNothing);
  });

  testWidgets('200 % text at 360 with a long name does not overflow', (
    tester,
  ) async {
    await open(
      tester,
      width: 360,
      textScale: 2,
      versions: [version('yt', 'Hello ${'very long name ' * 12}')],
      failed: const {'yt': OnlineFailure(OnlineFailureKind.server)},
    );
    expect(tester.takeException(), isNull);
  });
}
