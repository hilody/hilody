import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/l10n/gen/app_localizations.dart';
import 'package:kanaru/src/playback/domain/sleep_timer_state.dart';
import 'package:kanaru/src/playback/ui/sleep_timer/sleep_timer_announce.dart';
import 'package:kanaru/src/playback/ui/sleep_timer/sleep_timer_clock_builder.dart';
import 'package:kanaru/src/playback/ui/sleep_timer/sleep_timer_texts.dart';
import 'package:material_ui/material_ui.dart';

Future<SleepTimerTexts> texts(
  WidgetTester tester, {
  String locale = 'vi',
  bool use24 = true,
}) async {
  late SleepTimerTexts out;
  await tester.pumpWidget(
    MaterialApp(
      locale: Locale(locale),
      localizationsDelegates: [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: use24),
        child: child!,
      ),
      home: Builder(
        builder: (context) {
          out = SleepTimerTexts.of(context);
          return const SizedBox();
        },
      ),
    ),
  );
  await tester.pumpAndSettle();
  return out;
}

final _now = DateTime(2026, 11, 20, 23, 25);

void main() {
  testWidgets('durations in words', (tester) async {
    final t = await texts(tester);
    expect(t.minutesLabel(15), '15 phút');
    expect(t.minutesLabel(60), '1 giờ');
    expect(t.minutesLabel(90), '1 giờ 30');
    expect(t.chipLabel(15), '15 ph');
    expect(t.chipLabel(60), '1 giờ');
    expect(t.chipLabel(90), '1 giờ 30');
    expect(t.durationWords(90), '1 giờ 30 phút');
    expect(t.durationWords(120), '2 giờ');
    expect(t.unitMinutes(45), 'phút');
    expect(t.unitMinutes(90), 'phút · 1 giờ 30 phút');
  });

  testWidgets('stops-at texts are 24 hour whatever the device setting', (
    tester,
  ) async {
    var t = await texts(tester);
    expect(t.tileUntil(_now, 15), 'đến 23:40');
    expect(t.tileStartLabel(_now, 15), 'Bắt đầu 15 phút, dừng lúc 23:40');
    expect(t.stopsAt(_now, 45), 'Dừng lúc 00:10');
    expect(t.stopsAfterTracks(3), 'Tạm dừng sau 3 bài, tính cả bài này');
    t = await texts(tester, locale: 'en', use24: false);
    expect(t.tileUntil(_now, 15), 'until 23:40');
  });

  testWidgets('end-of rows', (tester) async {
    final t = await texts(tester);
    expect(t.leftTime(const Duration(minutes: 2, seconds: 48)), 'còn 2:48');
    expect(
      t.leftTime(const Duration(minutes: 29, seconds: 59, milliseconds: 400)),
      'còn 30:00',
    );
    expect(t.leftTime(const Duration(milliseconds: 400)), 'còn 0:01');
    expect(t.leftTracks(4), 'còn 4 bài');
    expect(
      t.leftTracks(7, time: const Duration(minutes: 28, seconds: 20)),
      'còn 7 bài · 29 phút',
    );
    expect(t.leftTracks(100, capped: true), 'còn 100+ bài');
  });

  testWidgets('end-of-queue line: counts, or repeat one without any', (
    tester,
  ) async {
    const queue = (tracks: 7, time: Duration(minutes: 29));
    final t = await texts(tester);
    expect(t.queueRunLine(queue, repeatsOne: false), 'còn 7 bài · 29 phút');
    expect(t.queueRunLine(queue, repeatsOne: true), 'Đang lặp một bài');
    final en = await texts(tester, locale: 'en');
    expect(en.queueRunLine(queue, repeatsOne: true), 'Repeating one track');
    const last = (tracks: 1, time: Duration(minutes: 3));
    expect(
      t.queueRunLine(last, repeatsOne: true),
      'Đang lặp một bài · dừng sau bài này',
    );
    expect(t.queueRunLine(last, repeatsOne: false), 'còn 1 bài · 3 phút');
  });

  testWidgets('status counts seconds, the reader text counts minutes', (
    tester,
  ) async {
    final t = await texts(tester);
    const running = SleepTimerState(
      mode: SleepTimerMode.minutes,
      remaining: Duration(minutes: 23, seconds: 41),
    );
    expect(t.statusText(running), 'Ngủ sau 23:41');
    expect(t.statusText(running, minutePrecision: true), 'Ngủ sau 24 phút');
    expect(t.pillLabel(running), '23:41');
    expect(t.entryLabel(running), 'Hẹn giờ ngủ: còn 23:41');
    expect(
      t.entryLabel(running, minutePrecision: true),
      'Hẹn giờ ngủ: còn 24 phút',
    );
    expect(t.entryStatusTooltip(running), 'Hẹn giờ ngủ: Ngủ sau 23:41');
    expect(t.menuLabel(running), 'Hẹn giờ ngủ · còn 23:41');
    expect(
      t.menuLabel(running, minutePrecision: true),
      'Hẹn giờ ngủ · còn 24 phút',
    );

    final held = running.copyWith(countingPaused: true);
    expect(t.statusText(held), 'Tạm dừng đếm · còn 23:41');
    expect(
      t.entryLabel(held, minutePrecision: true),
      'Hẹn giờ ngủ: còn 24 phút (tạm dừng đếm)',
    );
  });

  group('end of the queue', () {
    const queue = SleepTimerState(mode: SleepTimerMode.endOfQueue);

    testWidgets('the songs left, the kind still named', (tester) async {
      final t = await texts(tester);
      const short = (left: 7, total: 12);
      expect(t.pillLabel(queue, queue: short), '7 bài');
      expect(
        t.entryLabel(queue, minutePrecision: true, queue: short),
        'Hẹn giờ ngủ: hết hàng đợi, còn 7 bài',
      );
      expect(
        t.entryStatusTooltip(queue, queue: short),
        'Hẹn giờ ngủ: Tạm dừng khi hết hàng đợi, còn 7 bài',
      );
      expect(t.statusText(queue), 'Tạm dừng khi hết hàng đợi');
    });

    testWidgets('unknown count or repeat one: "Cuối hàng", kind only', (
      tester,
    ) async {
      final t = await texts(tester);
      for (final short in [null, (left: null, total: 12)]) {
        expect(t.pillLabel(queue, queue: short), 'Cuối hàng');
        expect(t.entryLabel(queue, queue: short), 'Hẹn giờ ngủ: hết hàng đợi');
        expect(
          t.entryStatusTooltip(queue, queue: short),
          'Hẹn giờ ngủ: Tạm dừng khi hết hàng đợi',
        );
      }
    });

    testWidgets('English: "1 track", "7 tracks", "1234 tracks"', (
      tester,
    ) async {
      final t = await texts(tester, locale: 'en');
      expect(t.pillLabel(queue, queue: (left: 1, total: 5)), '1 track');
      expect(t.pillLabel(queue, queue: (left: 7, total: 12)), '7 tracks');
      expect(
        t.pillLabel(queue, queue: (left: 1234, total: 2000)),
        '1234 tracks',
      );
      expect(t.pillLabel(queue), 'Queue end');
      expect(
        t.entryLabel(queue, queue: (left: 1, total: 5)),
        'Sleep timer: end of the queue, 1 track left',
      );
    });

    testWidgets('1000+ songs, Vietnamese', (tester) async {
      final t = await texts(tester);
      expect(t.pillLabel(queue, queue: (left: 1234, total: 2000)), '1234 bài');
    });

    testWidgets('the reserved texts follow the queue length, not the songs '
        'left, and include the fallback', (tester) async {
      final t = await texts(tester);
      List<String> reserved(int total) =>
          t.reserved(queue, queueTotal: total).texts;
      expect(reserved(7), ['9 bài', 'Cuối hàng']);
      expect(reserved(12), ['99 bài', 'Cuối hàng']);
      expect(reserved(1234), ['9999 bài', 'Cuối hàng']);
      expect(reserved(123456), ['999999 bài', 'Cuối hàng']);
      expect(t.reserved(queue).texts, ['9 bài', 'Cuối hàng']);
      // Same list, same value: a select does not rebuild.
      expect(
        t.reserved(queue, queueTotal: 1234),
        t.reserved(queue, queueTotal: 5000),
      );
      expect(
        t.reserved(queue, queueTotal: 1234),
        isNot(t.reserved(queue, queueTotal: 12345)),
      );
    });
  });

  testWidgets('tracks and end-of modes', (tester) async {
    final t = await texts(tester);
    const tracks = SleepTimerState(mode: SleepTimerMode.tracks, tracksLeft: 3);
    expect(t.pillLabel(tracks), '3 bài');
    expect(
      t.entryLabel(tracks, minutePrecision: true),
      'Hẹn giờ ngủ: còn 3 bài',
    );
    expect(t.statusText(tracks), 'Tạm dừng sau 3 bài');
    const album = SleepTimerState(mode: SleepTimerMode.endOfAlbum);
    expect(t.pillLabel(album), 'Album');
    expect(t.statusText(album), 'Tạm dừng khi hết album này');
    expect(t.entryLabel(album), 'Hẹn giờ ngủ: hết album này');
    expect(t.menuLabel(album), 'Hẹn giờ ngủ · hết album này');
    expect(t.entryLabel(const SleepTimerState.off()), 'Hẹn giờ ngủ');
    expect(t.menuLabel(const SleepTimerState.off()), 'Hẹn giờ ngủ');
  });

  testWidgets('announcements (vi and en)', (tester) async {
    var t = await texts(tester);
    final started = SleepTimerState(
      mode: SleepTimerMode.minutes,
      setLength: const Duration(minutes: 15),
      remaining: const Duration(minutes: 15),
      endsAt: DateTime(2026, 11, 20, 23, 40),
    );
    expect(
      t.announceStart(started, _now),
      'Đã hẹn giờ ngủ 15 phút, dừng lúc 23:40',
    );
    expect(
      t.announceStart(
        const SleepTimerState(
          mode: SleepTimerMode.tracks,
          tracksLeft: 3,
          tracksAtStart: 3,
        ),
        _now,
      ),
      'Đã hẹn giờ ngủ, tạm dừng sau 3 bài',
    );
    expect(
      t.announceStart(
        const SleepTimerState(mode: SleepTimerMode.endOfQueue),
        _now,
      ),
      'Đã hẹn giờ ngủ, tạm dừng khi hết hàng đợi',
    );
    expect(t.announceHeld, 'Đã tạm dừng đếm');
    expect(t.announceResumed, 'Đã tiếp tục đếm');
    expect(t.announceCancelled, 'Đã tắt hẹn giờ ngủ');
    expect(t.announceExpired, 'Hẹn giờ ngủ đã hết, nhạc đã tạm dừng');

    t = await texts(tester, locale: 'en');
    expect(
      t.announceStart(started, _now),
      'Sleep timer set for 15 minutes, stops at 23:40',
    );
    expect(t.announceCancelled, 'Sleep timer turned off');
  });

  testWidgets('the clock builder refreshes every 15 s and stops on dispose', (
    tester,
  ) async {
    var now = DateTime(2026, 11, 20, 23, 25);
    var builds = 0;
    Widget host() => MaterialApp(
      home: SleepTimerClockBuilder(
        clock: () => now,
        builder: (context, at) {
          builds++;
          return Text('${at.hour}:${at.minute}');
        },
      ),
    );
    await tester.pumpWidget(host());
    expect(find.text('23:25'), findsOneWidget);
    expect(builds, 1);

    now = DateTime(2026, 11, 20, 23, 26);
    await tester.pump(const Duration(seconds: 14));
    expect(find.text('23:25'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('23:26'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    final after = builds;
    await tester.pump(const Duration(seconds: 60));
    expect(builds, after);
  });
}
