import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/library/domain/scan_status.dart';
import 'package:hilody/src/library/state/scan/scan_capabilities.dart';
import 'package:hilody/src/library/state/scan_providers.dart';
import 'package:hilody/src/library/ui/scan/scan_card_state.dart';
import 'package:hilody/src/library/ui/scan/scan_progress_card.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

final _t0 = DateTime(2026, 11, 10, 12);

// reuse-ok: test-fake: scenario double: also a ScanOrigin, so `is ScanOrigin` checks see it
class _Commands implements LibraryScanCommands, ScanOrigin {
  @override
  Future<void> rescanUnreadable() async {}

  _Commands(this.lastFinishWasRequested);

  @override
  final bool lastFinishWasRequested;

  int rescans = 0;

  @override
  Future<void> rescan({bool full = false}) async => rescans++;
}

ScanFinished _finished({int tracks = 242, int added = 242, DateTime? at}) =>
    ScanFinished(
      tracks: tracks,
      albums: 186,
      artists: 142,
      added: added,
      at: at ?? _t0,
    );

void main() {
  late StreamController<ScanStatus> status;
  late DateTime now;
  late _Commands commands;

  setUp(() {
    status = StreamController<ScanStatus>();
    addTearDown(() => unawaited(status.close()));
    now = _t0;
  });

  Future<void> pumpCard(
    WidgetTester tester, {
    double textScale = 1,
    bool requested = true,
    String locale = 'en',
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 800);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          scanStatusProvider.overrideWith((ref) => status.stream),
          libraryScanCommandsProvider.overrideWithValue(
            commands = _Commands(requested),
          ),
        ],
        child: MaterialApp(
          theme: buildHilodyTheme(brightness: Brightness.light),
          locale: Locale(locale),
          localizationsDelegates: [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: Scaffold(body: ScanProgressCard(now: () => now)),
        ),
      ),
    );
  }

  Future<void> emit(WidgetTester tester, ScanStatus s) async {
    status.add(s);
    await tester.pump();
    await tester.pump();
  }

  double? bar(WidgetTester tester) =>
      tester.widget<KProgressBar>(find.byType(KProgressBar)).value;

  testWidgets('shows nothing before the first status and while idle', (
    tester,
  ) async {
    await pumpCard(tester);
    expect(find.byType(ProgressNoticeCard), findsNothing);
    await emit(tester, const ScanIdle());
    expect(find.byType(ProgressNoticeCard), findsNothing);
  });

  testWidgets('a status stream error shows nothing', (tester) async {
    await pumpCard(tester);
    status.addError(StateError('boom'));
    await tester.pump();
    await tester.pump();
    expect(find.byType(ProgressNoticeCard), findsNothing);
  });

  testWidgets('listing, and a phase with no total, stay invisible', (
    tester,
  ) async {
    await pumpCard(tester);
    await emit(
      tester,
      const ScanRunning(phase: ScanPhase.listing, done: 0, total: 0),
    );
    expect(find.byType(ProgressNoticeCard), findsNothing);
    await emit(
      tester,
      const ScanRunning(phase: ScanPhase.tags, done: 0, total: 0),
    );
    expect(find.byType(ProgressNoticeCard), findsNothing);
    await emit(
      tester,
      const ScanRunning(phase: ScanPhase.covers, done: 0, total: 0),
    );
    expect(find.byType(ProgressNoticeCard), findsNothing);
  });

  testWidgets('tags fill the first half of the bar, covers the second', (
    tester,
  ) async {
    await pumpCard(tester);
    await emit(
      tester,
      const ScanRunning(phase: ScanPhase.tags, done: 120, total: 242),
    );
    expect(find.text('Scanning the library'), findsOneWidget);
    expect(find.text('Reading tags and covers · 120 / 242 songs'), findsOne);
    expect(bar(tester), closeTo(120 / 242 / 2, 1e-9));

    await emit(
      tester,
      const ScanRunning(phase: ScanPhase.covers, done: 0, total: 242),
    );
    expect(bar(tester), 0.5);

    await emit(
      tester,
      const ScanRunning(phase: ScanPhase.covers, done: 242, total: 242),
    );
    expect(bar(tester), 1.0);
  });

  testWidgets('a fresh scan that added tracks shows the summary, then hides '
      'after 4 s', (tester) async {
    await pumpCard(tester);
    await emit(tester, _finished());
    expect(find.text('Added 242 songs'), findsOneWidget);
    expect(find.text('186 albums · 142 artists'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsNothing);

    await tester.pump(const Duration(seconds: 3));
    expect(find.text('Added 242 songs'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1, milliseconds: 1));
    expect(find.byType(ProgressNoticeCard), findsNothing);
  });

  testWidgets('a new announcement after the first one hid shows again', (
    tester,
  ) async {
    await pumpCard(tester);
    await emit(tester, _finished());
    await tester.pump(const Duration(seconds: 5));
    expect(find.byType(ProgressNoticeCard), findsNothing);

    now = _t0.add(const Duration(seconds: 5));
    await emit(tester, _finished(added: 3, at: now));
    expect(find.text('Added 3 songs'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    expect(find.byType(ProgressNoticeCard), findsNothing);
  });

  testWidgets('an empty library says so, offers Change folders, then hides', (
    tester,
  ) async {
    await pumpCard(tester);
    await emit(tester, _finished(tracks: 0, added: 0));
    expect(find.text('No songs found'), findsOneWidget);
    expect(find.widgetWithText(TextButton, 'Change folders'), findsOneWidget);
    expect(find.byType(FilledButton), findsNothing);
    expect(find.byType(OutlinedButton), findsNothing);
    expect(find.byType(LinearProgressIndicator), findsNothing);
    await tester.pump(const Duration(seconds: 5));
    expect(find.byType(ProgressNoticeCard), findsNothing);
  });

  testWidgets('an empty library found by the startup scan stays quiet', (
    tester,
  ) async {
    await pumpCard(tester, requested: false);
    await emit(tester, _finished(tracks: 0, added: 0));
    expect(find.byType(ProgressNoticeCard), findsNothing);
  });

  testWidgets('counts show a thousands separator', (tester) async {
    await pumpCard(tester);
    await emit(
      tester,
      const ScanRunning(phase: ScanPhase.tags, done: 1200, total: 2418),
    );
    expect(
      find.text('Reading tags and covers · 1,200 / 2,418 songs'),
      findsOneWidget,
    );
    await emit(tester, _finished(tracks: 2418, added: 2418));
    expect(find.text('Added 2,418 songs'), findsOneWidget);
  });

  testWidgets('Vietnamese groups thousands with a dot', (tester) async {
    await pumpCard(tester, locale: 'vi');
    await emit(tester, _finished(tracks: 2418, added: 2418));
    expect(find.text('Đã thêm 2.418 bài'), findsOneWidget);
  });

  testWidgets('a scan that added nothing stays invisible', (tester) async {
    await pumpCard(tester);
    await emit(tester, _finished(added: 0));
    expect(find.byType(ProgressNoticeCard), findsNothing);
  });

  testWidgets('a summary 11 s old is not shown', (tester) async {
    await pumpCard(tester);
    await emit(
      tester,
      _finished(at: _t0.subtract(const Duration(seconds: 11))),
    );
    expect(find.byType(ProgressNoticeCard), findsNothing);
  });

  testWidgets('a summary 8 s old hides when its 10 s are up', (tester) async {
    await pumpCard(tester);
    await emit(tester, _finished(at: _t0.subtract(const Duration(seconds: 8))));
    expect(find.text('Added 242 songs'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2, milliseconds: 1));
    expect(find.byType(ProgressNoticeCard), findsNothing);
  });

  testWidgets('a failed scan shows the failed card; Try again rescans', (
    tester,
  ) async {
    await pumpCard(tester);
    await emit(tester, const ScanFailed('permission'));
    expect(find.text('Could not scan the library'), findsOneWidget);
    expect(
      find.text(
        'Could not read the music folders. Check access and try again.',
      ),
      findsOneWidget,
    );
    expect(find.byType(LinearProgressIndicator), findsNothing);
    expect(find.widgetWithText(KErrorAction, 'Try again'), findsOneWidget);
    await tester.tap(find.text('Try again'));
    expect(commands.rescans, 1);
  });

  testWidgets('a retry that nothing answers offers Try again once more', (
    tester,
  ) async {
    await pumpCard(tester);
    await emit(tester, const ScanFailed('permission'));
    await tester.tap(find.text('Try again'));
    await tester.pump();
    expect(find.text('Scanning the library'), findsOneWidget);
    await tester.pump(scanRetryWait);
    expect(find.text('Try again'), findsOneWidget);
  });

  testWidgets('the failed card stays however long ago it failed, until a '
      'scan succeeds', (tester) async {
    await pumpCard(tester);
    await emit(tester, const ScanFailed('io'));
    now = now.add(const Duration(minutes: 30));
    await tester.pump(const Duration(minutes: 30));
    expect(find.text('Could not scan the library'), findsOneWidget);
    await emit(
      tester,
      const ScanRunning(phase: ScanPhase.tags, done: 1, total: 10),
    );
    expect(find.text('Could not scan the library'), findsNothing);
    expect(find.text('Scanning the library'), findsOneWidget);
  });

  testWidgets('Try again shows the scanning card at once, then follows the '
      'scan', (tester) async {
    await pumpCard(tester);
    await emit(tester, const ScanFailed('io'));
    await tester.tap(find.text('Try again'));
    await tester.pump();
    expect(find.text('Scanning the library'), findsOneWidget);
    expect(find.text('Could not scan the library'), findsNothing);
    expect(
      tester
          .widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator))
          .value,
      isNull,
    );
    // Listing has no total: the card stays as it is.
    await emit(
      tester,
      const ScanRunning(phase: ScanPhase.listing, done: 0, total: 0),
    );
    expect(find.text('Scanning the library'), findsOneWidget);
    await emit(
      tester,
      const ScanRunning(phase: ScanPhase.tags, done: 10, total: 100),
    );
    expect(find.textContaining('10 / 100'), findsOneWidget);
    // The flag is gone: a later failure shows the failed card.
    await emit(tester, const ScanFailed('io'));
    expect(find.text('Could not scan the library'), findsOneWidget);
  });

  testWidgets('a scan that fails again right after Try again shows the '
      'failed card', (tester) async {
    await pumpCard(tester);
    await emit(tester, const ScanFailed('io'));
    await tester.tap(find.text('Try again'));
    await tester.pump();
    await emit(
      tester,
      const ScanRunning(phase: ScanPhase.listing, done: 0, total: 0),
    );
    await emit(tester, const ScanFailed('io'));
    expect(find.text('Could not scan the library'), findsOneWidget);
    expect(find.text('Scanning the library'), findsNothing);
  });

  testWidgets('a failure right after Try again, with no listing between, '
      'shows the failed card', (tester) async {
    await pumpCard(tester);
    await emit(tester, const ScanFailed('io'));
    await tester.tap(find.text('Try again'));
    await tester.pump();
    expect(find.text('Scanning the library'), findsOneWidget);
    // A new, equal failure (the scanner publishes a fresh object).
    await emit(tester, ScanFailed(String.fromCharCodes('io'.codeUnits)));
    expect(find.text('Could not scan the library'), findsOneWidget);
    expect(find.text('Scanning the library'), findsNothing);
  });

  testWidgets('a startup scan in listing shows nothing', (tester) async {
    await pumpCard(tester, requested: false);
    await emit(
      tester,
      const ScanRunning(phase: ScanPhase.listing, done: 0, total: 0),
    );
    expect(find.byType(ProgressNoticeCard), findsNothing);
  });

  testWidgets('a scan that found nothing explains what to do', (tester) async {
    await pumpCard(tester);
    await emit(tester, _finished(tracks: 0, added: 0));
    expect(find.text('No songs found'), findsOneWidget);
    expect(
      find.text('Add another folder or remove some exclusions'),
      findsOneWidget,
    );
  });

  testWidgets('the text fits at 150 %', (tester) async {
    await pumpCard(tester, textScale: 1.5);
    await emit(
      tester,
      const ScanRunning(phase: ScanPhase.tags, done: 120, total: 242),
    );
    expect(tester.takeException(), isNull);
    await emit(tester, _finished());
    expect(tester.takeException(), isNull);
    expect(find.text('Added 242 songs'), findsOneWidget);
  });

  test('the bar never goes back when tags hand over to covers', () {
    double at(ScanPhase p, int done) => (scanCardStateOf(
      ScanRunning(phase: p, done: done, total: 10),
      _t0,
    ) as ScanCardProgress).progress;
    var last = -1.0;
    for (final p in [ScanPhase.tags, ScanPhase.covers]) {
      for (var done = 0; done <= 10; done++) {
        final v = at(p, done);
        expect(v, greaterThanOrEqualTo(last));
        last = v;
      }
    }
  });
}
