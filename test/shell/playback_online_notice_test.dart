import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/l10n/gen/app_localizations_en.dart';
import 'package:hilody/l10n/gen/app_localizations_vi.dart';
import 'package:hilody/src/platform/domain/media_permissions.dart';
import 'package:hilody/src/platform/state/media_permissions_provider.dart';
import 'package:hilody/src/playback/domain/play_failure.dart';
import 'package:hilody/src/playback/domain/playable.dart';
import 'package:hilody/src/playback/domain/playback_notice.dart';
import 'package:hilody/src/playback/domain/remote_origin.dart';
import 'package:hilody/src/playback/domain/repeat_mode.dart';
import 'package:hilody/src/playback/state/now_playing_panel.dart';
import 'package:hilody/src/plugins/state/source_problems_provider.dart';
import 'package:hilody/src/shell/ui/playback_notice_listener.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart' hide RepeatMode;

import '../screens/home/support/home_host.dart';

PausedRateLimited _limited({
  Duration length = const Duration(seconds: 60),
  Duration remaining = const Duration(seconds: 48),
  void Function()? retry,
}) => PausedRateLimited(
  sourceName: 'Audius',
  pauseLength: length,
  remaining: remaining,
  retry: retry ?? () {},
);

StoppedAtFailure _stopped({void Function()? next}) => StoppedAtFailure(
  'Song',
  const PlayFailure(
    PlayFailureKind.refused,
    sourceName: 'Audius',
    code: '403',
    cause: RemoteFailureCause.linkRefused,
  ),
  inRow: 1,
  next: next,
);

/// A hand-moved wall clock for the countdown.
class _Clock {
  DateTime t = DateTime.utc(2026, 1, 1);
  DateTime call() => t;
}

/// Moves [clock] and the test clock by [d] together.
Future<void> _advance(WidgetTester tester, _Clock clock, Duration d) async {
  clock.t = clock.t.add(d);
  await tester.pump(d);
}

/// Pumps a page whose button shows [notice]; returns nothing, taps go through
/// the finders.
Future<void> _show(
  WidgetTester tester,
  PlaybackNotice notice, {
  double textScale = 1,
  Size size = const Size(400, 800),
  List<RouteBase> routes = const [],
  _Clock? clock,
  ProviderContainer? container,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (context, _) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () =>
                  showPlaybackNotice(context, notice, now: clock?.call),
              child: const Text('show'),
            ),
          ),
        ),
      ),
      ...routes,
    ],
  );
  addTearDown(router.dispose);
  // The app always runs under a ProviderScope (the listener is a Consumer).
  final scope = container ?? ProviderContainer();
  if (container == null) addTearDown(scope.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: scope,
      child: MaterialApp.router(
        routerConfig: router,
        theme: buildHilodyTheme(brightness: Brightness.light),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
      ),
    ),
  );
  await tester.tap(find.text('show'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

void main() {
  final en = AppLocalizationsEn();
  final vi = AppLocalizationsVi();

  group('notice words', () {
    test('remote track failures', () {
      const link = TrackFailed(
        'Blinding Lights',
        sourceName: 'Audius',
        cause: RemoteFailureCause.linkRefused,
        code: '403',
      );
      expect(
        noticeText(vi, link),
        'Không phát được “Blinding Lights”: Audius không trả link phát (403)',
      );
      expect(
        noticeText(en, link),
        'Could not play “Blinding Lights”: Audius returned no stream link (403)',
      );
      const format = TrackFailed(
        'Song',
        sourceName: 'Audius',
        cause: RemoteFailureCause.formatUnsupported,
      );
      expect(
        noticeText(vi, format),
        'Không phát được “Song”: Hilody chưa phát được định dạng của Audius',
      );
      expect(
        noticeText(en, format),
        "Could not play “Song”: Hilody cannot play Audius's format yet",
      );
      const gone = TrackFailed(
        'Song',
        sourceName: 'Audius',
        cause: RemoteFailureCause.gone,
      );
      expect(noticeText(vi, gone), 'Bỏ qua “Song”: không còn trên Audius');
      expect(noticeText(en, gone), 'Skipped “Song”: no longer on Audius');
      const goneMany = TrackFailed(
        '1 Phút',
        sourceName: 'Navidrome',
        cause: RemoteFailureCause.gone,
        count: 2,
      );
      expect(
        noticeText(vi, goneMany),
        'Bỏ qua “1 Phút” và 1 bài nữa: không còn trên Navidrome',
      );
      expect(
        noticeText(en, goneMany),
        'Skipped “1 Phút” and 1 more: no longer on Navidrome',
      );
      const other = TrackFailed(
        'Song',
        cause: RemoteFailureCause.other,
        code: '500',
      );
      expect(noticeText(vi, other), 'Không phát được “Song” (500)');
      expect(noticeText(en, other), 'Could not play “Song” (500)');
      // A cause without what its sentence needs falls back to the plain one.
      const bare = TrackFailed('Song', cause: RemoteFailureCause.gone);
      expect(noticeText(en, bare), 'Could not play “Song”');
    });

    test('a restricted or live song has its own words and no retry', () {
      for (final (cause, kind, one, many, stopped) in [
        (
          RemoteFailureCause.restricted,
          PlayFailureKind.restricted,
          'Bỏ qua “Song”: Audius không cho bạn nghe bài này',
          'Bỏ qua “Song” và 1 bài nữa: Audius không cho bạn nghe',
          'Audius không cho bạn nghe “Song”. Có thể do vùng hoặc gói trả phí.',
        ),
        (
          RemoteFailureCause.live,
          PlayFailureKind.live,
          'Bỏ qua “Song”: đang phát trực tiếp, Hilody chưa phát được',
          'Bỏ qua “Song” và 1 bài nữa: đang phát trực tiếp, Hilody chưa phát được',
          '“Song” đang phát trực tiếp: Hilody chưa phát được.',
        ),
      ]) {
        TrackFailed skipped(int count) => TrackFailed(
          'Song',
          sourceName: 'Audius',
          cause: cause,
          count: count,
        );
        final stop = StoppedAtFailure(
          'Song',
          PlayFailure(kind, sourceName: 'Audius', cause: cause),
          inRow: 1,
          next: () {},
        );
        expect(noticeText(vi, skipped(1)), one);
        expect(noticeText(vi, skipped(2)), many);
        expect(noticeText(vi, stop), stopped);
        expect(noticeText(en, skipped(1)), contains('Song'));
        expect(noticeAction(stop), NoticeAction.next);
        expect(noticeSecondAction(stop), isNull);
      }
    });

    test('paused notices', () {
      final offline = PausedOffline(retry: () {});
      expect(
        noticeText(vi, offline),
        'Không có mạng: chưa phát được bài trực tuyến',
      );
      expect(noticeText(en, offline), 'No network: online tracks cannot play');
      expect(
        noticeText(vi, _limited()),
        'Audius tạm dừng 1 phút (429). Phát tiếp được sau 0:48.',
      );
      expect(
        noticeText(en, _limited()),
        'Audius paused for 1 minute (429). Playback can resume in 0:48.',
      );
      expect(
        noticeText(vi, _limited(remaining: Duration.zero)),
        'Audius đã hết tạm dừng.',
      );
      expect(
        noticeText(en, _limited(remaining: Duration.zero)),
        'Audius is no longer paused.',
      );
      const config = PausedNeedsConfig(sourceName: 'Audius', installId: 'a');
      expect(noticeText(vi, config), 'Audius cần cấu hình trước khi phát.');
      expect(
        noticeText(en, config),
        'Audius needs setting up before it can play.',
      );
      final busy = PausedSourceBusy(sourceName: 'Audius', retry: () {});
      expect(noticeText(vi, busy), 'Audius chưa trả lời: tạm dừng ở bài này.');
      expect(
        noticeText(en, busy),
        'Audius is not answering: paused at this track.',
      );
    });

    test('length and time formatting', () {
      expect(pauseLengthText(vi, const Duration(seconds: 60)), '1 phút');
      expect(pauseLengthText(vi, const Duration(seconds: 90)), '2 phút');
      expect(pauseLengthText(vi, const Duration(seconds: 45)), '45 giây');
      expect(pauseLengthText(en, const Duration(seconds: 60)), '1 minute');
      expect(pauseLengthText(en, const Duration(seconds: 90)), '2 minutes');
      expect(pauseLengthText(en, const Duration(seconds: 1)), '1 second');
    });

    test('only online notices with something to do carry an action', () {
      expect(noticeAction(const TrackFailed('Song')), isNull);
      expect(noticeAction(const FirstTrack()), isNull);
      expect(noticeAction(_stopped()), isNull);
      expect(noticeAction(_stopped(next: () {})), NoticeAction.next);
      expect(noticeAction(PausedOffline(retry: () {})), NoticeAction.retry);
      expect(noticeAction(_limited()), NoticeAction.retry);
      expect(
        noticeAction(const PausedNeedsConfig(sourceName: 'A', installId: 'a')),
        NoticeAction.openSettings,
      );
    });

    test('only pausing notices stay open until dismissed', () {
      expect(noticeStaysUntilDismissed(PausedOffline(retry: () {})), isTrue);
      expect(
        noticeStaysUntilDismissed(
          PausedSourceBusy(sourceName: 'Audius', retry: () {}),
        ),
        isTrue,
      );
      expect(
        noticeStaysUntilDismissed(
          const PausedNeedsConfig(sourceName: 'Audius', installId: 'a'),
        ),
        isTrue,
      );
      expect(
        noticeStaysUntilDismissed(
          const PausedNeedsConfig(
            sourceName: 'Navidrome',
            origin: CloudOrigin('uid-1', kind: 'subsonic'),
          ),
        ),
        isTrue,
      );
      expect(noticeStaysUntilDismissed(_stopped()), isTrue);
      expect(noticeStaysUntilDismissed(const TrackFailed('Song')), isFalse);
      expect(noticeStaysUntilDismissed(const SourceSlow('Audius')), isFalse);
      expect(noticeStaysUntilDismissed(_limited()), isFalse);
      expect(noticeStaysUntilDismissed(const FirstTrack()), isFalse);
      expect(noticeStaysUntilDismissed(const QueueEnd()), isFalse);
      expect(noticeStaysUntilDismissed(const QueueEmpty()), isFalse);
      expect(noticeStaysUntilDismissed(const FocusDenied()), isFalse);
      expect(
        noticeStaysUntilDismissed(
          const TrackSkipped('Song', UnplayableReason.missing, 1),
        ),
        isFalse,
      );
      expect(
        noticeStaysUntilDismissed(const RepeatCycled(RepeatMode.one)),
        isFalse,
      );
    });
  });

  group('two buttons', () {
    StoppedAtFailure stop(
      PlayFailureKind kind, {
      void Function()? next,
      void Function()? retry,
      String? sourceName,
    }) => StoppedAtFailure(
      'Song',
      PlayFailure(kind, sourceName: sourceName),
      inRow: 1,
      next: next,
      retry: retry,
    );

    test('what fixes the song comes first, then the next song', () {
      for (final (notice, first) in [
        (stop(PlayFailureKind.fileMissing, next: () {}), NoticeAction.rescan),
        (
          stop(PlayFailureKind.refused, next: () {}, retry: () {}),
          NoticeAction.retry,
        ),
        (PausedOffline(retry: () {}, next: () {}), NoticeAction.retry),
        (
          PausedSourceBusy(sourceName: 'A', retry: () {}, next: () {}),
          NoticeAction.retry,
        ),
      ]) {
        expect(noticeAction(notice), first);
        expect(noticeSecondAction(notice), NoticeAction.next);
      }
      for (final notice in [
        stop(PlayFailureKind.fileUnreadable, next: () {}),
        stop(PlayFailureKind.fileMissing),
        PausedOffline(retry: () {}),
      ]) {
        expect(noticeSecondAction(notice), isNull);
      }
      expect(
        noticeAction(stop(PlayFailureKind.noPermission)),
        NoticeAction.grant,
      );
    });

    test('words of a stop on the asked song', () {
      for (final (kind, words) in [
        (PlayFailureKind.gone, '“Song” không còn trên Drive.'),
        (
          PlayFailureKind.removedFromLibrary,
          '“Song” đã được loại khỏi thư viện.',
        ),
        (PlayFailureKind.sourceRemoved, 'Plugin đã gỡ.'),
        (
          PlayFailureKind.sourceLocked,
          'Bản Free dùng 2 nguồn nhạc. Pro không giới hạn.',
        ),
        (PlayFailureKind.accountLocked, 'Tài khoản “Drive” cần Hilody Pro.'),
        (
          PlayFailureKind.accountUnsupported,
          'Bản Hilody này không hỗ trợ tài khoản “Drive”.',
        ),
        (PlayFailureKind.noPermission, 'Hilody không còn quyền đọc nhạc.'),
      ]) {
        expect(noticeText(vi, stop(kind, sourceName: 'Drive')), words);
      }
    });

    testWidgets('Allow asks for the permission again', (tester) async {
      final port = FakeMediaPermissions(FakeMediaPermissions.missing);
      final container = ProviderContainer(
        overrides: [mediaPermissionsProvider.overrideWithValue(port)],
      );
      addTearDown(container.dispose);
      await _show(
        tester,
        stop(PlayFailureKind.noPermission),
        container: container,
      );
      await tester.tap(find.text('Allow'));
      await tester.pumpAndSettle();
      expect(port.requests, 1);
    });

    Future<FakeMediaPermissions> tapAllow(
      WidgetTester tester,
      MediaPermissionState before,
      MediaPermissionState now,
    ) async {
      final port = FakeMediaPermissions(before);
      final container = ProviderContainer(
        overrides: [mediaPermissionsProvider.overrideWithValue(port)],
      );
      addTearDown(container.dispose);
      // The cached state is read before it changes outside the app.
      await container.read(mediaPermissionStateProvider.future);
      port.state = now;
      await _show(
        tester,
        stop(PlayFailureKind.noPermission),
        container: container,
      );
      await tester.tap(find.text('Allow'));
      await tester.pumpAndSettle();
      return port;
    }

    testWidgets('Allow asks even when the cached state says granted', (
      tester,
    ) async {
      final port = await tapAllow(
        tester,
        FakeMediaPermissions.granted,
        FakeMediaPermissions.missing,
      );
      expect((port.requests, port.settingsOpened), (1, 0));
    });

    testWidgets('Allow opens the settings when refused for good', (
      tester,
    ) async {
      final port = await tapAllow(
        tester,
        FakeMediaPermissions.blocked,
        FakeMediaPermissions.blocked,
      );
      expect(port.settingsOpened, 1);
    });

    testWidgets('both show, and the second one plays on', (tester) async {
      var next = 0;
      var retried = 0;
      await _show(
        tester,
        PausedOffline(retry: () => retried++, next: () => next++),
      );
      expect(find.text('Try again'), findsOneWidget);
      await tester.tap(find.text('Next song'));
      await tester.pumpAndSettle();
      expect((next, retried), (1, 0));
      expect(find.byType(SnackBar), findsNothing);
    });
  });

  group('snack bars', () {
    testWidgets('a local notice has no action and closes after 4 s', (
      tester,
    ) async {
      await _show(tester, const TrackFailed('Song'));
      expect(find.textContaining('Skipped “Song”'), findsOneWidget);
      expect(find.byType(SnackBarAction), findsNothing);
      expect(find.bySemanticsLabel('Close'), findsNothing);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(find.textContaining('Skipped “Song”'), findsNothing);
    });

    testWidgets('pausing notices stay past 10 s and close on close button', (
      tester,
    ) async {
      for (final notice in <PlaybackNotice>[
        PausedOffline(retry: () {}),
        PausedSourceBusy(sourceName: 'Audius', retry: () {}),
        const PausedNeedsConfig(sourceName: 'Audius', installId: 'a'),
        _stopped(next: () {}),
      ]) {
        await _show(tester, notice);
        await tester.pump(const Duration(seconds: 10));
        await tester.pumpAndSettle();
        expect(find.byType(SnackBar), findsOneWidget);
        expect(find.bySemanticsLabel('Close'), findsOneWidget);
        await tester.tap(find.bySemanticsLabel('Close'));
        await tester.pumpAndSettle();
        expect(find.byType(SnackBar), findsNothing);
      }
    });

    testWidgets('a newer notice replaces a pausing notice', (tester) async {
      await _show(tester, PausedSourceBusy(sourceName: 'Audius', retry: () {}));
      final context = tester.element(find.text('show'));
      showPlaybackNotice(context, const QueueEnd());
      await tester.pumpAndSettle();
      expect(find.text('End of the queue'), findsOneWidget);
      expect(find.textContaining('paused at this track'), findsNothing);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('retry runs the callback once', (tester) async {
      var calls = 0;
      await _show(tester, PausedOffline(retry: () => calls++));
      expect(
        find.text('No network: online tracks cannot play'),
        findsOneWidget,
      );
      await tester.tap(find.text('Try again'));
      await tester.pump();
      expect(calls, 1);
    });

    testWidgets('a stop offers the next song, once', (tester) async {
      var calls = 0;
      await _show(tester, _stopped(next: () => calls++));
      await tester.tap(find.text('Next song'));
      await tester.pump();
      expect(calls, 1);
    });

    testWidgets('needs-config closes the panel and opens the plugin page', (
      tester,
    ) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      container.read(nowPlayingPanelProvider.notifier).open();
      await _show(
        tester,
        container: container,
        const PausedNeedsConfig(sourceName: 'Audius', installId: 'aud 1'),
        routes: [
          GoRoute(
            path: '/settings/plugins/p/:id',
            builder: (_, state) =>
                Scaffold(body: Text('plugin ${state.pathParameters['id']}')),
          ),
        ],
      );
      await tester.tap(find.text('Open settings'));
      await tester.pumpAndSettle();
      expect(find.text('plugin aud 1'), findsOneWidget);
      expect(container.read(nowPlayingPanelProvider).open, isFalse);
    });

    testWidgets('a cloud account without a kind has no page to open', (
      tester,
    ) async {
      await _show(
        tester,
        const PausedNeedsConfig(
          sourceName: 'Navidrome',
          origin: CloudOrigin('uid'),
        ),
      );
      expect(
        find.text('Navidrome needs setting up before it can play.'),
        findsOneWidget,
      );
      expect(find.byType(SnackBarAction), findsNothing);
    });

    testWidgets('a cloud account opens by kind and uid, then is let go', (
      tester,
    ) async {
      final opened = <(String, String)>[];
      final container = ProviderContainer(
        overrides: [
          openCloudAccountProvider.overrideWith(
            (ref, router) =>
                (kind, uid) => opened.add((kind, uid)),
          ),
        ],
      );
      addTearDown(container.dispose);
      await _show(
        tester,
        container: container,
        const PausedNeedsConfig(
          sourceName: 'Navidrome',
          origin: CloudOrigin('uid', kind: 'subsonic'),
        ),
      );
      final router = GoRouter.of(tester.element(find.text('show')));
      await tester.tap(find.byType(SnackBarAction));
      await tester.pumpAndSettle();
      expect(opened, [('subsonic', 'uid')]);
      // ignore: deprecated_member_use -- riverpod 3.5 has no `.exist` yet
      expect(container.exists(openCloudAccountProvider(router)), isFalse);
    });

    testWidgets('countdown: disabled, ticks, enables, then closes', (
      tester,
    ) async {
      var calls = 0;
      final clock = _Clock();
      await _show(
        tester,
        _limited(remaining: const Duration(seconds: 3), retry: () => calls++),
        clock: clock,
      );
      final retry = find.widgetWithText(TextButton, 'Try again');
      expect(
        find.text(
          'Audius paused for 1 minute (429). Playback can resume in 0:03.',
        ),
        findsOneWidget,
      );
      expect(tester.getSemantics(retry), isSemantics(isEnabled: false));
      // Still there well past the usual 4 s.
      await _advance(tester, clock, const Duration(seconds: 2));
      expect(find.textContaining('resume in 0:01'), findsOneWidget);
      await tester.tap(retry, warnIfMissed: false);
      expect(calls, 0);
      await _advance(tester, clock, const Duration(seconds: 1));
      expect(find.text('Audius is no longer paused.'), findsOneWidget);
      expect(tester.getSemantics(retry), isSemantics(isEnabled: true));
      // Closes 4 s after the end.
      await _advance(tester, clock, const Duration(seconds: 3));
      expect(find.byType(SnackBar), findsOneWidget);
      await _advance(tester, clock, const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(find.byType(SnackBar), findsNothing);
      expect(calls, 0);
    });

    testWidgets('a clock jump while the device sleeps ends the count', (
      tester,
    ) async {
      final clock = _Clock();
      await _show(
        tester,
        _limited(remaining: const Duration(seconds: 45)),
        clock: clock,
      );
      clock.t = clock.t.add(const Duration(minutes: 10));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Audius is no longer paused.'), findsOneWidget);
      expect(
        tester.getSemantics(find.widgetWithText(TextButton, 'Try again')),
        isSemantics(isEnabled: true),
      );
    });

    testWidgets('a clock moved backwards never shows more than the start', (
      tester,
    ) async {
      final clock = _Clock();
      await _show(
        tester,
        _limited(remaining: const Duration(seconds: 30)),
        clock: clock,
      );
      clock.t = clock.t.subtract(const Duration(minutes: 2));
      await tester.pump(const Duration(seconds: 1));
      expect(find.textContaining('resume in 0:30'), findsOneWidget);
    });

    testWidgets('without a test clock the countdown uses the real time', (
      tester,
    ) async {
      await _show(tester, _limited(remaining: const Duration(seconds: 30)));
      expect(find.textContaining('resume in 0:30'), findsOneWidget);
      expect(
        tester.getSemantics(find.widgetWithText(TextButton, 'Try again')),
        isSemantics(isEnabled: false),
      );
    });

    testWidgets('countdown stays 10 s while counting', (tester) async {
      final clock = _Clock();
      await _show(
        tester,
        _limited(remaining: const Duration(seconds: 30)),
        clock: clock,
      );
      await _advance(tester, clock, const Duration(seconds: 10));
      expect(find.byType(SnackBar), findsOneWidget);
      expect(find.textContaining('resume in 0:20'), findsOneWidget);
    });

    testWidgets('retry after the countdown calls back', (tester) async {
      var calls = 0;
      final clock = _Clock();
      await _show(
        tester,
        _limited(remaining: const Duration(seconds: 1), retry: () => calls++),
        clock: clock,
      );
      await _advance(tester, clock, const Duration(seconds: 1));
      await tester.tap(find.widgetWithText(TextButton, 'Try again'));
      await tester.pump();
      expect(calls, 1);
    });

    testWidgets('countdown follows the deadline after a big jump', (
      tester,
    ) async {
      final clock = _Clock();
      await _show(
        tester,
        _limited(remaining: const Duration(seconds: 45)),
        clock: clock,
      );
      final retry = find.widgetWithText(TextButton, 'Try again');
      // One tick fires 30 s late: the text must show the real time left.
      clock.t = clock.t.add(const Duration(seconds: 30));
      await tester.pump(const Duration(seconds: 1));
      expect(find.textContaining('resume in 0:15'), findsOneWidget);
      expect(tester.getSemantics(retry), isSemantics(isEnabled: false));
      // Another late tick past the deadline enables the button at once.
      clock.t = clock.t.add(const Duration(seconds: 60));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Audius is no longer paused.'), findsOneWidget);
      expect(tester.getSemantics(retry), isSemantics(isEnabled: true));
    });

    testWidgets('the ended sentence is a live region, the ticks are not', (
      tester,
    ) async {
      final clock = _Clock();
      await _show(
        tester,
        _limited(remaining: const Duration(seconds: 2)),
        clock: clock,
      );
      // The snack bar itself is already a live region, so look at the
      // sentence's own Semantics node.
      Finder liveSentence(Finder text) => find.ancestor(
        of: text,
        matching: find.byWidgetPredicate(
          (w) =>
              w is Semantics &&
              w.child is Text &&
              w.properties.liveRegion == true,
        ),
      );
      await _advance(tester, clock, const Duration(seconds: 1));
      expect(liveSentence(find.textContaining('resume in 0:01')), findsNothing);
      await _advance(tester, clock, const Duration(seconds: 1));
      expect(
        liveSentence(find.text('Audius is no longer paused.')),
        findsOneWidget,
      );
    });

    testWidgets('a source-busy notice retries once', (tester) async {
      var calls = 0;
      await _show(
        tester,
        PausedSourceBusy(sourceName: 'Audius', retry: () => calls++),
      );
      expect(
        find.text('Audius is not answering: paused at this track.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Try again'));
      await tester.pump();
      expect(calls, 1);
    });

    testWidgets('a swiped counting bar leaves no timer behind', (tester) async {
      final clock = _Clock();
      await _show(
        tester,
        _limited(remaining: const Duration(seconds: 30)),
        clock: clock,
      );
      await tester.drag(find.byType(SnackBar), const Offset(0, 300));
      await tester.pumpAndSettle();
      expect(find.byType(SnackBar), findsNothing);
      expect(tester.takeException(), isNull);
      // The test ends without a pending periodic timer.
    });

    testWidgets('needs-config without a router shows no action and logs', (
      tester,
    ) async {
      final records = <LogRecord>[];
      final previous = Logger.root.level;
      Logger.root.level = Level.ALL;
      final sub = Logger.root.onRecord.listen(records.add);
      addTearDown(() async {
        await sub.cancel();
        Logger.root.level = previous;
      });
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showPlaybackNotice(
                  context,
                  const PausedNeedsConfig(sourceName: 'Audius', installId: 'a'),
                ),
                child: const Text('show'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('show'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(
        find.text('Audius needs setting up before it can play.'),
        findsOneWidget,
      );
      expect(find.byType(SnackBarAction), findsNothing);
      expect(
        records.where(
          (r) => r.loggerName == 'PlaybackNotice' && r.level == Level.WARNING,
        ),
        hasLength(1),
      );
    });

    testWidgets('a newer notice replaces a counting one', (tester) async {
      await _show(tester, _limited(remaining: const Duration(seconds: 30)));
      final context = tester.element(find.text('show'));
      showPlaybackNotice(context, const QueueEnd());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(seconds: 40));
      expect(tester.takeException(), isNull);
      expect(find.textContaining('resume in'), findsNothing);
    });

    testWidgets('200 % text: no overflow, retry below the sentence', (
      tester,
    ) async {
      var calls = 0;
      await _show(tester, PausedOffline(retry: () => calls++), textScale: 2);
      expect(tester.takeException(), isNull);
      final text = tester.getRect(
        find.text('No network: online tracks cannot play'),
      );
      final button = tester.getRect(
        find.widgetWithText(TextButton, 'Try again'),
      );
      expect(button.top, greaterThanOrEqualTo(text.bottom));
      await tester.tap(find.text('Try again'));
      expect(calls, 1);
    });

    testWidgets('600 px, 100 %: retry stays right of a wrapped sentence', (
      tester,
    ) async {
      // The test font is far wider than the real one: on a narrower bar the
      // label passes the width where the action moves below.
      await _show(tester, _limited(), size: const Size(600, 800));
      expect(tester.takeException(), isNull);
      final text = tester.getRect(find.textContaining('paused for'));
      final button = tester.getRect(
        find.widgetWithText(TextButton, 'Try again'),
      );
      // The sentence wraps to two lines, the button stays on its right.
      expect(text.height, greaterThan(24));
      expect(button.left, greaterThanOrEqualTo(text.right));
    });

    testWidgets('countdown at 200 % does not overflow', (tester) async {
      await _show(tester, _limited(), textScale: 2, size: const Size(412, 800));
      expect(tester.takeException(), isNull);
      final button = tester.getRect(
        find.widgetWithText(TextButton, 'Try again'),
      );
      final text = tester.getRect(find.textContaining('paused for'));
      expect(button.top, greaterThanOrEqualTo(text.bottom));
    });
  });

  group('an extension\'s words on a busy source', () {
    final calls = <String>[];
    SourceProblem problem({
      bool action = true,
      SourceProblemButton? only,
      bool helped = false,
    }) => SourceProblem(
      only: only,
      text: (_) => 'Own sentence',
      shortText: (_) => 'Own words',
      actionLabel: action ? (_) => 'Own action' : null,
      onAction: action
          ? (_) async {
              calls.add('own');
              return helped;
            }
          : null,
    );
    PausedSourceBusy busy({String songId = 'a', bool next = true}) =>
        PausedSourceBusy(
          sourceName: 'Audius',
          retry: () => calls.add('retry'),
          next: next ? () => calls.add('next') : null,
          installId: 'i',
          songId: songId,
        );

    Future<ProviderContainer> show(
      WidgetTester tester,
      PlaybackNotice notice, {
      SourceProblem? attached,
      double textScale = 1,
    }) async {
      calls.clear();
      final container = ProviderContainer();
      addTearDown(container.dispose);
      if (attached != null) {
        container
            .read(sourceProblemsProvider.notifier)
            .attach('i', attached, songId: 'a');
      }
      await _show(
        tester,
        notice,
        container: container,
        textScale: textScale,
        size: const Size(412, 800),
      );
      return container;
    }

    testWidgets('sentence and action replace the first button', (tester) async {
      await show(tester, busy(), attached: problem());
      expect(find.text('Own sentence'), findsOneWidget);
      expect(find.text('Try again'), findsNothing);
      expect(find.text('Next song'), findsOneWidget);
      await tester.tap(find.text('Own action'));
      await tester.pumpAndSettle();
      expect(calls, ['own']);
    });

    testWidgets('an action that helped plays again, though the bar has gone', (
      tester,
    ) async {
      await show(tester, busy(), attached: problem(helped: true));
      await tester.tap(find.text('Own action'));
      await tester.pumpAndSettle();
      expect(calls, ['own', 'retry']);
    });

    testWidgets('with no next song the retry stays', (tester) async {
      await show(tester, busy(next: false), attached: problem());
      expect(find.text('Own action'), findsOneWidget);
      expect(find.text('Try again'), findsOneWidget);
    });

    testWidgets('without an action both buttons stay', (tester) async {
      await show(tester, busy(), attached: problem(action: false));
      expect(find.text('Own sentence'), findsOneWidget);
      expect(find.text('Try again'), findsOneWidget);
      expect(find.text('Next song'), findsOneWidget);
    });

    testWidgets('only one of the app buttons is kept when asked', (
      tester,
    ) async {
      for (final (action, only, next, shown) in [
        (true, SourceProblemButton.retry, true, ['Own action', 'Try again']),
        (true, SourceProblemButton.next, true, ['Own action', 'Next song']),
        (false, SourceProblemButton.retry, true, ['Try again']),
        (false, SourceProblemButton.next, true, ['Next song']),
        (true, SourceProblemButton.next, false, ['Own action', 'Try again']),
        (false, SourceProblemButton.next, false, ['Try again']),
      ]) {
        await show(
          tester,
          busy(next: next),
          attached: problem(action: action, only: only),
        );
        for (final label in ['Own action', 'Try again', 'Next song']) {
          expect(
            find.text(label),
            shown.contains(label) ? findsOneWidget : findsNothing,
            reason: '$label: $only, action $action, next $next',
          );
        }
        await tester.tap(find.text(shown.last));
        await tester.pumpAndSettle();
        expect(calls, [
          shown.last == 'Try again' ? 'retry' : 'next',
        ], reason: '$only, action $action, next $next');
        // A new tree for the next case.
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('another song and a lost network keep the app words', (
      tester,
    ) async {
      await show(tester, busy(songId: 'b'), attached: problem());
      expect(find.text('Own sentence'), findsNothing);
      expect(find.text(en.playbackNoticePausedBusy('Audius')), findsOneWidget);
      expect(find.text('Try again'), findsOneWidget);

      await show(tester, PausedOffline(retry: () {}), attached: problem());
      expect(find.text('Own sentence'), findsNothing);
      expect(find.text(en.playbackNoticePausedOffline), findsOneWidget);
    });

    testWidgets('200 % text does not overflow', (tester) async {
      await show(tester, busy(), attached: problem(), textScale: 2);
      expect(tester.takeException(), isNull);
      expect(find.text('Own action'), findsOneWidget);
    });
  });
}
