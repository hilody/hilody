import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/l10n/gen/app_localizations_en.dart';
import 'package:hilody/l10n/gen/app_localizations_vi.dart';
import 'package:hilody/src/online/domain/source/source_list.dart';
import 'package:hilody/src/online/state/source/playing_sources_provider.dart';
import 'package:hilody/src/playback/domain/audio_engine.dart';
import 'package:hilody/src/playback/domain/play_failure.dart';
import 'package:hilody/src/playback/domain/playable.dart';
import 'package:hilody/src/playback/domain/playback_loading.dart';
import 'package:hilody/src/playback/domain/playback_notice.dart';
import 'package:hilody/src/playback/domain/remote_origin.dart';
import 'package:hilody/src/playback/domain/remote_playback.dart';
import 'package:hilody/src/playback/domain/repeat_mode.dart';
import 'package:hilody/src/shell/ui/playback_notice_listener.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart' hide RepeatMode;

import '../online/match/match_fakes.dart' show playingRow;
import '../playback/support/controller_harness.dart' show ctx;
import '../playback/support/fake_remote_playback.dart';
import '../playback/support/ui_host.dart';
import '../support/async_settle.dart';

void main() {
  test('every notice has words in both languages', () {
    final en = AppLocalizationsEn();
    final vi = AppLocalizationsVi();
    const skipped = TrackSkipped('Song', UnplayableReason.missing, 1);
    const many = TrackSkipped('Song', UnplayableReason.missing, 3);
    expect(noticeText(en, skipped), 'Skipped “Song”: file is gone');
    expect(noticeText(vi, skipped), 'Bỏ qua “Song”: tệp không còn');
    expect(noticeText(en, many), contains('2 more'));
    expect(noticeText(vi, many), contains('2 bài nữa'));
    const offline = TrackSkipped('Song', UnplayableReason.offline, 1);
    const offlineMany = TrackSkipped('Song', UnplayableReason.offline, 3);
    expect(noticeText(en, offline), 'Skipped “Song”: no network');
    expect(noticeText(vi, offline), 'Bỏ qua “Song”: không có mạng');
    expect(
      noticeText(en, offlineMany),
      'Skipped “Song” and 2 more: no network',
    );
    expect(
      noticeText(vi, offlineMany),
      'Bỏ qua “Song” và 2 bài nữa: không có mạng',
    );
    expect(
      noticeText(en, const TrackFailed('Song')),
      'Skipped “Song”: Hilody can’t read the file yet',
    );
    expect(
      noticeText(vi, const TrackFailed('Song')),
      'Bỏ qua “Song”: Hilody chưa đọc được tệp',
    );
    expect(
      noticeText(vi, const TrackFailed('Song', count: 3)),
      'Bỏ qua “Song” và 2 bài nữa: Hilody chưa đọc được tệp',
    );
    expect(
      noticeText(vi, const TrackSkipped('Song', null, 3)),
      'Bỏ qua “Song” và 2 bài nữa: không phát được',
    );
    for (final reason in [
      UnplayableReason.remote,
      UnplayableReason.hidden,
      UnplayableReason.removedSource,
    ]) {
      expect(
        noticeText(vi, TrackSkipped('Song', reason, 1)),
        'Bỏ qua “Song”: không phát được',
      );
    }
    expect(
      noticeText(vi, const TrackSkipped('Song', UnplayableReason.cue, 1)),
      'Bỏ qua “Song”: Hilody chưa đọc được tệp',
    );
    for (final (kind, inRow, allMissing, words) in [
      (PlayFailureKind.fileMissing, 1, true, 'Không tìm thấy tệp của “Song”.'),
      (
        PlayFailureKind.fileUnreadable,
        2,
        false,
        'Hilody chưa đọc được tệp “Song”.',
      ),
      (PlayFailureKind.gone, 1, false, '“Song” không còn trên Audius.'),
      (
        PlayFailureKind.format,
        1,
        false,
        'Không phát được “Song”: Hilody chưa phát được định dạng của Audius',
      ),
      (PlayFailureKind.refused, 1, false, 'Không phát được “Song” (403)'),
      (
        PlayFailureKind.fileUnreadable,
        3,
        false,
        '3 bài liền không phát được: đã tạm dừng.',
      ),
      (
        PlayFailureKind.fileMissing,
        3,
        true,
        '3 bài liền không tìm thấy tệp: đã tạm dừng.',
      ),
    ]) {
      final notice = StoppedAtFailure(
        'Song',
        PlayFailure(
          kind,
          sourceName: 'Audius',
          code: '403',
          cause: switch (kind) {
            PlayFailureKind.gone => RemoteFailureCause.gone,
            PlayFailureKind.format => RemoteFailureCause.formatUnsupported,
            _ => null,
          },
        ),
        inRow: inRow,
        allMissing: allMissing,
      );
      expect(noticeText(vi, notice), words);
      expect(noticeText(en, notice), isNotEmpty);
      expect(noticeStaysUntilDismissed(notice), isTrue);
      expect(
        noticeAction(notice),
        kind == PlayFailureKind.fileMissing ? NoticeAction.rescan : null,
      );
    }
    expect(noticeText(en, const FirstTrack()), 'This is the first track');
    expect(noticeText(vi, const FirstTrack()), 'Đây là bài đầu');
    expect(noticeText(en, const QueueEnd()), 'End of the queue');
    expect(noticeText(vi, const QueueEnd()), 'Hết hàng đợi');
    expect(noticeText(en, const QueueEmpty()), 'The queue is empty');
    expect(noticeText(vi, const QueueEmpty()), 'Hàng đợi trống');
    expect(
      noticeText(vi, const FocusDenied()),
      'Không phát được: ứng dụng khác đang dùng âm thanh',
    );
    expect(noticeText(en, const FocusDenied()), contains('another app'));
    expect(
      noticeText(vi, const RepeatCountDropped(2)),
      'Bài đã chuyển, chưa đặt lặp',
    );
    expect(vi.playbackNoticeRepeatThis, 'Lặp bài này');
    expect(
      noticeText(en, const RepeatCountDropped(2)),
      'Song changed, repeat not set',
    );
    expect(en.playbackNoticeRepeatThis, 'Repeat this song');
    expect(noticeAction(const RepeatCountDropped(2)), isNull);
    expect(
      noticeAction(RepeatCountDropped(2, apply: () async {})),
      NoticeAction.repeatCurrent,
    );
    expect(
      noticeStaysUntilDismissed(RepeatCountDropped(2, apply: () async {})),
      isFalse,
    );
  });

  test('a long title is cut at 40 whole characters', () {
    final vi = AppLocalizationsVi();
    final title = '${'a' * 39}👨‍👩‍👧 tail';
    final cut = '${'a' * 39}👨‍👩‍👧…';
    for (final notice in <PlaybackNotice>[
      TrackSkipped(title, UnplayableReason.missing, 1),
      TrackSkipped(title, UnplayableReason.sourceRemoved, 1),
      TrackSkipped(title, null, 2),
      TrackFailed(title),
      TrackFailed(
        title,
        sourceName: 'Audius',
        cause: RemoteFailureCause.other,
        code: '500',
      ),
      StoppedAtFailure(
        title,
        const PlayFailure(PlayFailureKind.fileMissing),
        inRow: 1,
      ),
    ]) {
      expect(noticeText(vi, notice), contains('“$cut”'));
    }
  });

  test('the repeat notices name the mode in both languages', () {
    final en = AppLocalizationsEn();
    final vi = AppLocalizationsVi();
    for (final (mode, textEn, textVi) in [
      (RepeatMode.off, 'Repeat: off', 'Lặp: tắt'),
      (RepeatMode.all, 'Repeat: whole queue', 'Lặp: cả hàng đợi'),
      (RepeatMode.one, 'Repeat: this song', 'Lặp: bài này'),
    ]) {
      expect(noticeText(en, RepeatCycled(mode)), textEn);
      expect(noticeText(vi, RepeatCycled(mode)), textVi);
    }
  });

  test('skips for a removed plugin or a locked source have their words', () {
    final en = AppLocalizationsEn();
    final vi = AppLocalizationsVi();
    const removed = TrackSkipped(
      'Shape of You',
      UnplayableReason.sourceRemoved,
      1,
    );
    const removedMany = TrackSkipped(
      'Shape of You',
      UnplayableReason.sourceRemoved,
      3,
    );
    const locked = TrackSkipped('Shape of You', UnplayableReason.proLocked, 1);
    const lockedMany = TrackSkipped(
      'Shape of You',
      UnplayableReason.proLocked,
      3,
    );
    expect(noticeText(vi, removed), 'Bỏ qua “Shape of You”: plugin đã gỡ');
    expect(noticeText(vi, removedMany), contains('và 2 bài nữa: plugin đã gỡ'));
    expect(noticeText(vi, locked), 'Bỏ qua “Shape of You”: không phát được');
    expect(
      noticeText(vi, lockedMany),
      contains('và 2 bài nữa: không phát được'),
    );
    expect(noticeText(en, removed), contains('plugin was removed'));
    expect(noticeText(en, lockedMany), contains('2 more'));
    expect(noticeText(en, locked), "Skipped “Shape of You”: can't play");
  });

  test('a blocked cloud source skips with the words of a locked one', () {
    for (final l10n in [AppLocalizationsEn(), AppLocalizationsVi()]) {
      for (final reason in [
        UnplayableReason.sourceNotRegistered,
        UnplayableReason.sourceLocked,
      ]) {
        for (final count in [1, 3]) {
          expect(
            noticeText(l10n, TrackSkipped('Song', reason, count)),
            noticeText(
              l10n,
              TrackSkipped('Song', UnplayableReason.proLocked, count),
            ),
          );
        }
      }
    }
  });

  test('the slow-source notice has words in both languages, no action', () {
    const slow = SourceSlow('Zing');
    expect(
      noticeText(AppLocalizationsEn(), slow),
      'Zing is slow to answer, still loading…',
    );
    expect(
      noticeText(AppLocalizationsVi(), slow),
      'Zing trả lời chậm, vẫn đang tải…',
    );
    expect(noticeAction(slow), isNull);
  });

  group('another source', () {
    const other = 'Other source';
    final en = AppLocalizationsEn();

    /// The sources, answered when the test says.
    late Completer<List<SourceRowData>> sources;
    final slowSources = FutureProvider<List<SourceRowData>>(
      (ref) => sources.future,
    );

    /// A refused (or [cause]) remote song the user asked for, alone in the
    /// queue when [alone].
    Future<UiHost> stop(
      WidgetTester tester, {
      RemoteFailureCause cause = RemoteFailureCause.restricted,
      bool alone = false,
    }) async {
      sources = Completer();
      final remote = FakeRemotePlayback()
        ..fallback = RemoteFailure(
          RemoteFailureKind.track,
          origin: const PluginOrigin('inst-1'),
          sourceName: 'Zing',
          cause: cause,
        );
      final host = await pumpWithPlayer(
        tester,
        const PlaybackNoticeListener(child: Text('page')),
        play: false,
        remoteTracks: 1,
        remote: remote,
        overrides: [
          playingSourcesProvider.overrideWith((ref) => ref.watch(slowSources)),
        ],
      );
      host.h.engine.failEveryRemoteLoad = true;
      await host.run(
        tester,
        alone
            ? () => host.h.c.playTracks(
                [host.h.tracks.first],
                startIndex: 0,
                context: ctx,
              )
            : host.h.play,
      );
      await settleIo(tester);
      return host;
    }

    /// The slow sources arrive, 300 ms late.
    Future<void> checked(WidgetTester tester) async {
      await tester.pump(const Duration(milliseconds: 300));
      sources.complete([playingRow('other')]);
      await settleIo(tester);
      await tester.pumpAndSettle();
    }

    for (final cause in [
      RemoteFailureCause.restricted,
      RemoteFailureCause.gone,
    ]) {
      testWidgets('$cause: shown once, after slow sources, with two buttons', (
        tester,
      ) async {
        final semantics = tester.ensureSemantics();
        await stop(tester, cause: cause);
        expect(find.byType(SnackBar), findsNothing);
        await checked(tester);
        expect(find.text(other), findsOneWidget);
        expect(find.text(en.playbackNoticeNextSong), findsOneWidget);
        expect(find.bySemanticsLabel(en.onlineOtherSourceRead), findsOneWidget);
        semantics.dispose();
      });
    }

    testWidgets('the last song of the queue has only the one', (tester) async {
      await stop(tester, alone: true);
      await checked(tester);
      expect(find.text(other), findsOneWidget);
      expect(find.text(en.playbackNoticeNextSong), findsNothing);
    });

    testWidgets('a live stream is said as before', (tester) async {
      await stop(tester, cause: RemoteFailureCause.live);
      await checked(tester);
      expect(find.byType(SnackBar), findsOneWidget);
      expect(find.text(other), findsNothing);
    });

    testWidgets('nothing once the user moved on while it was checking', (
      tester,
    ) async {
      final host = await stop(tester);
      await host.run(tester, host.h.c.next);
      await checked(tester);
      expect(find.text(other), findsNothing);
    });
  });

  group('pause at volume 0', () {
    const text = 'Paused because the sound is off';

    Future<UiHost> start(WidgetTester tester) => pumpWithPlayer(
      tester,
      const PlaybackNoticeListener(child: Text('page')),
      routes: [
        GoRoute(
          path: '/settings/playback',
          builder: (_, state) => Text('section ${state.uri.query}'),
        ),
      ],
    );

    Future<void> silence(WidgetTester tester, UiHost host) async {
      await host.run(tester, () => host.h.c.pauseForSilence(hold: true));
      await settleIo(tester);
      await tester.pumpAndSettle();
    }

    testWidgets('Settings leads to the row', (tester) async {
      final host = await start(tester);
      await silence(tester, host);
      expect(find.text(text), findsOneWidget);
      await tester.tap(find.text('Settings'));
      await tester.pumpAndSettle();
      expect(find.text('section section=silence'), findsOneWidget);
    });

    testWidgets('closes on Play', (tester) async {
      final host = await start(tester);
      await silence(tester, host);
      expect(find.text(text), findsOneWidget);
      await host.run(tester, host.h.play);
      await settleIo(tester);
      await tester.pumpAndSettle();
      expect(find.text(text), findsNothing);
    });

    testWidgets('gone after 4 seconds', (tester) async {
      final host = await start(tester);
      await silence(tester, host);
      expect(find.text(text), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(find.text(text), findsNothing);
    });

    testWidgets('nothing while the app is away, nor on return', (tester) async {
      final host = await start(tester);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await silence(tester, host);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text(text), findsNothing);
    });
  });

  group('slow-source notice gate', () {
    const opening = PlaybackLoading(entryId: 1, kind: LoadingKind.opening);
    test('shown while the load goes on, also in a window without focus', () {
      for (final life in [
        null,
        AppLifecycleState.resumed,
        AppLifecycleState.inactive,
      ]) {
        expect(
          slowNoticeStillUseful(lifecycle: life, loading: opening),
          isTrue,
        );
      }
    });

    test('dropped when the app is hidden or paused', () {
      for (final life in [
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
        AppLifecycleState.detached,
      ]) {
        expect(
          slowNoticeStillUseful(lifecycle: life, loading: opening),
          isFalse,
        );
      }
    });

    test('dropped when the load is over', () {
      expect(
        slowNoticeStillUseful(
          lifecycle: AppLifecycleState.resumed,
          loading: PlaybackLoading.none,
        ),
        isFalse,
      );
    });
  });

  group('slow-source notice on screen', () {
    const slow = Duration(seconds: 10);
    const text = 'Zing is slow to answer, still loading…';

    Future<UiHost> start(WidgetTester tester) async {
      final host = await pumpWithPlayer(
        tester,
        const PlaybackNoticeListener(child: Text('page')),
        play: false,
        remoteTracks: 2,
        remote: FakeRemotePlayback(),
      );
      host.h.engine.holdSound = true;
      await host.run(tester, host.h.play);
      return host;
    }

    testWidgets('shown once at 10 s of silence', (tester) async {
      final host = await start(tester);
      await host.run(tester, () async => host.h.loadingTicker.fireFor(slow));
      await settleIo(tester);
      expect(find.text(text), findsOneWidget);
      expect(find.byType(SnackBarAction), findsNothing);
    });

    testWidgets('hidden when the sound comes; other bars stay', (tester) async {
      final host = await start(tester);
      await host.run(tester, () async => host.h.loadingTicker.fireFor(slow));
      await settleIo(tester);
      expect(find.text(text), findsOneWidget);
      host.h.engine.setSounding(true);
      await host.run(tester, () async {});
      await settleIo(tester);
      await tester.pumpAndSettle();
      expect(find.text(text), findsNothing);
    });

    testWidgets('a bar of another notice is not closed with the load', (
      tester,
    ) async {
      final host = await start(tester);
      await host.run(tester, () async => host.h.loadingTicker.fireFor(slow));
      await settleIo(tester);
      await host.run(tester, host.h.c.previous);
      await settleIo(tester);
      expect(find.text('This is the first track'), findsOneWidget);
      host.h.engine.setSounding(true);
      await host.run(tester, () async {});
      await settleIo(tester);
      expect(find.text('This is the first track'), findsOneWidget);
    });

    testWidgets('a bar still queued behind another never shows once the load '
        'is over', (tester) async {
      final host = await start(tester);
      await host.run(tester, host.h.c.previous);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('This is the first track'), findsOneWidget);
      await host.run(tester, () async => host.h.loadingTicker.fireFor(slow));
      await tester.pump();
      // The slow bar waits while the first one leaves; the sound comes now.
      host.h.engine.setSounding(true);
      await host.run(tester, () async {});
      await tester.pumpAndSettle(const Duration(seconds: 1));
      expect(find.text(text), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('app hidden at 10 s: none then, none on return', (
      tester,
    ) async {
      final host = await start(tester);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      await host.run(tester, () async => host.h.loadingTicker.fireFor(slow));
      await settleIo(tester);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      await settleIo(tester);
      expect(find.text(text), findsNothing);
    });
  });

  group('pausing notice on screen', () {
    const busyText = 'Zing is not answering: paused at this track.';

    Future<UiHost> startPaused(WidgetTester tester) async {
      final remote = FakeRemotePlayback()
        ..fallback = const RemoteFailure(
          RemoteFailureKind.busy,
          origin: PluginOrigin('inst-1'),
          sourceName: 'Zing',
        );
      final host = await pumpWithPlayer(
        tester,
        const PlaybackNoticeListener(child: Text('page')),
        play: false,
        remoteTracks: 1,
        remote: remote,
      );
      host.h.engine.failEveryRemoteLoad = true;
      await host.run(tester, host.h.play);
      await settleIo(tester);
      await tester.pumpAndSettle();
      expect(find.text(busyText), findsOneWidget);
      return host;
    }

    testWidgets('closes the skip bar it would otherwise wait behind', (
      tester,
    ) async {
      final remote = FakeRemotePlayback()
        ..fallback = const RemoteFailure(
          RemoteFailureKind.busy,
          origin: PluginOrigin('inst-1'),
          sourceName: 'Zing',
        );
      final host = await pumpWithPlayer(
        tester,
        const PlaybackNoticeListener(child: Text('page')),
        play: false,
        remoteTracks: 1,
        remote: remote,
      );
      await host.run(tester, () => host.h.playUnasked(start: 1));
      await host.run(
        tester,
        () async =>
            host.h.engine.emit(EngineFailed(host.h.loadedToken, 'bad file')),
      );
      await settleIo(tester);
      await tester.pump(const Duration(seconds: 1));
      expect(find.textContaining('Skipped'), findsOneWidget);

      // A second skip and the pause, with no frame between them.
      host.h.engine.failEveryRemoteLoad = true;
      await host.run(tester, () async {
        host.h.engine.emit(EngineFailed(host.h.loadedToken, 'bad file'));
        await host.h.settle();
        await host.h.play();
      });
      await settleIo(tester);
      // Past the slide of the bars, well before the skip bar's 4 s.
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 400));
      }
      expect(find.text(busyText), findsOneWidget);
      expect(find.textContaining('Skipped'), findsNothing);
    });

    testWidgets('stays past 10 s with a close button until dismissed', (
      tester,
    ) async {
      await startPaused(tester);
      await tester.pump(const Duration(seconds: 10));
      await tester.pumpAndSettle();
      expect(find.text(busyText), findsOneWidget);
      expect(find.bySemanticsLabel('Close'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Close'));
      await tester.pumpAndSettle();
      expect(find.text(busyText), findsNothing);
    });

    testWidgets('closes when the action is tapped', (tester) async {
      final host = await startPaused(tester);
      host.h.engine.failEveryRemoteLoad = false;
      await tester.pump(const Duration(seconds: 10));
      expect(find.text(busyText), findsOneWidget);
      await host.tap(tester, find.text('Try again'));
      await tester.pumpAndSettle();
      expect(find.text(busyText), findsNothing);
      expect(host.h.c.intent.name, 'playing');
    });

    testWidgets('closes when playback starts again with Play', (tester) async {
      final host = await startPaused(tester);
      host.h.engine.failEveryRemoteLoad = false;
      await tester.pump(const Duration(seconds: 10));
      expect(find.text(busyText), findsOneWidget);
      await host.run(tester, host.h.c.play);
      await settleIo(tester);
      await tester.pumpAndSettle();
      expect(find.text(busyText), findsNothing);
    });

    testWidgets('closes when another song starts playing', (tester) async {
      final host = await startPaused(tester);
      await tester.pump(const Duration(seconds: 10));
      expect(find.text(busyText), findsOneWidget);
      // Entry 1 is the first local track after the single remote track.
      final localEntryId = host.h.c.queueState.items[1].entryId;
      await host.run(tester, () => host.h.c.playEntry(localEntryId));
      await settleIo(tester);
      await tester.pumpAndSettle();
      expect(find.text(busyText), findsNothing);
    });

    testWidgets(
      'a newer notice replaces it and is not closed when playback resumes',
      (tester) async {
        final host = await startPaused(tester);
        host.h.engine.failEveryRemoteLoad = false;
        await host.run(tester, host.h.c.previous);
        await settleIo(tester);
        await tester.pumpAndSettle();
        expect(find.text('This is the first track'), findsOneWidget);
        expect(find.text(busyText), findsNothing);
        await host.run(tester, host.h.c.play);
        await settleIo(tester);
        await tester.pump();
        expect(find.text('This is the first track'), findsOneWidget);
      },
    );

    testWidgets('closes when Next moves to another track while paused', (
      tester,
    ) async {
      final host = await startPaused(tester);
      final firstEntry = host.h.c.queueState.currentItem!.entryId;
      await host.run(tester, host.h.c.next);
      await settleIo(tester);
      await tester.pumpAndSettle();
      expect(host.h.c.queueState.currentItem!.entryId, isNot(firstEntry));
      expect(host.h.c.intent.name, 'paused');
      expect(find.text(busyText), findsNothing);
      expect(find.text('Try again'), findsNothing);
    });

    testWidgets('Retry tapped while leaving after Next does not play the new '
        'track', (tester) async {
      final host = await startPaused(tester);
      host.h.engine.failEveryRemoteLoad = false;
      final firstEntry = host.h.c.queueState.currentItem!.entryId;
      await host.run(tester, host.h.c.next);
      await settleIo(tester);
      if (find.text('Try again').evaluate().isNotEmpty) {
        await tester.tap(find.text('Try again'));
        await host.run(tester, () async {});
      }
      await tester.pumpAndSettle();
      await settleIo(tester);
      expect(host.h.c.queueState.currentItem!.entryId, isNot(firstEntry));
      expect(host.h.c.intent.name, 'paused');
      expect(find.text(busyText), findsNothing);
    });

    testWidgets('closes when the queue is emptied while paused', (
      tester,
    ) async {
      final host = await startPaused(tester);
      final entries = host.h.c.queueState.items.map((i) => i.entryId).toSet();
      await host.run(tester, () => host.h.c.remove(entries));
      await settleIo(tester);
      await tester.pumpAndSettle();
      expect(host.h.c.queueState.currentItem, isNull);
      expect(find.text(busyText), findsNothing);
    });

    Future<(UiHost, BuildContext)> pumpReadyWithInitialToast(
      WidgetTester tester,
    ) async {
      late BuildContext ctx;
      final remote = FakeRemotePlayback()
        ..fallback = const RemoteFailure(
          RemoteFailureKind.busy,
          origin: PluginOrigin('inst-1'),
          sourceName: 'Zing',
        );
      final host = await pumpWithPlayer(
        tester,
        PlaybackNoticeListener(
          child: Builder(
            builder: (c) {
              ctx = c;
              return const Text('page');
            },
          ),
        ),
        play: false,
        remoteTracks: 1,
        remote: remote,
      );
      host.h.engine.failEveryRemoteLoad = true;
      showAppSnackBar(ctx, 'Initial toast');
      await tester.pumpAndSettle();
      expect(find.text('Initial toast'), findsOneWidget);
      return (host, ctx);
    }

    testWidgets(
      'a pause queued behind a leaving toast is replaced by FirstTrack',
      (tester) async {
        final (host, _) = await pumpReadyWithInitialToast(tester);
        // Remote load fails while Initial toast is fully on screen, so the
        // pause queues behind its exit animation.
        await host.run(tester, host.h.play);
        await settleIo(tester);
        // Previous raises FirstTrack before Initial toast finishes leaving.
        await host.run(tester, host.h.c.previous);
        await settleIo(tester);
        await tester.pumpAndSettle();
        expect(find.text('This is the first track'), findsOneWidget);
        expect(find.text(busyText), findsNothing);
        expect(find.text('Try again'), findsNothing);
        await tester.pump(const Duration(seconds: 10));
        await tester.pumpAndSettle();
        expect(find.text(busyText), findsNothing);
        expect(find.byType(SnackBar), findsNothing);
      },
    );

    testWidgets('two pauses queued behind a leaving toast both clear on Play', (
      tester,
    ) async {
      final (host, _) = await pumpReadyWithInitialToast(tester);
      await host.run(tester, host.h.play);
      await settleIo(tester);
      // Second pause while Initial toast is still leaving.
      await host.run(tester, host.h.c.play);
      await settleIo(tester);
      await tester.pumpAndSettle();
      expect(find.text(busyText), findsOneWidget);
      host.h.engine.failEveryRemoteLoad = false;
      await host.run(tester, host.h.c.play);
      await settleIo(tester);
      await tester.pumpAndSettle();
      expect(find.text(busyText), findsNothing);
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets(
      'an intervening Undo replaces a queued pause and still commits',
      (tester) async {
        final (host, ctx) = await pumpReadyWithInitialToast(tester);
        var closed = 0;
        await host.run(tester, host.h.play);
        await settleIo(tester);
        showAppSnackBar(
          ctx,
          'Removed',
          actionLabel: 'Undo',
          onAction: () {},
          onClosedWithoutAction: () => closed++,
        );
        await tester.pumpAndSettle();
        expect(find.text('Removed'), findsOneWidget);
        expect(find.text(busyText), findsNothing);
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();
        expect(closed, 1);
        expect(find.byType(SnackBar), findsNothing);
      },
    );
  });

  testWidgets('a notice becomes a snack bar while a track is current', (
    tester,
  ) async {
    final host = await pumpWithPlayer(
      tester,
      const PlaybackNoticeListener(child: Text('page')),
    );
    expect(find.byType(SnackBar), findsNothing);
    // Previous at the first entry raises the "first track" notice.
    await tester.pump();
    await host.run(tester, host.h.c.previous);
    await settleIo(tester);
    expect(find.text('This is the first track'), findsOneWidget);
  });

  testWidgets('a notice is still shown after the last track is gone', (
    tester,
  ) async {
    final host = await pumpWithPlayer(
      tester,
      const PlaybackNoticeListener(child: Text('page')),
    );
    final entries = host.h.c.queueState.items.map((i) => i.entryId).toSet();
    await host.run(tester, () async {
      await host.h.c.remove(entries);
    });
    // No track now; Play on the empty queue raises "queue empty".
    await host.run(tester, host.h.c.play);
    await settleIo(tester);
    expect(find.text('The queue is empty'), findsOneWidget);
    expect(find.text('page'), findsOneWidget);
  });

  testWidgets('a listener that was not started shows nothing', (tester) async {
    final host = await pumpWithPlayer(
      tester,
      const PlaybackNoticeListener(autoStart: false, child: Text('page')),
      play: false,
    );
    await host.run(tester, host.h.c.play);
    await settleIo(tester);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('start() listens at once, in the caller\'s frame', (
    tester,
  ) async {
    final key = GlobalKey<PlaybackNoticeListenerState>();
    final host = await pumpWithPlayer(
      tester,
      PlaybackNoticeListener(
        key: key,
        autoStart: false,
        child: const Text('page'),
      ),
    );
    key.currentState!.start();
    // A second start does not subscribe twice.
    key.currentState!.start();
    await host.run(tester, host.h.c.previous);
    await settleIo(tester);
    expect(find.text('This is the first track'), findsOneWidget);
    expect(find.byType(SnackBar), findsOneWidget);
  });

  testWidgets('the same notice twice shows twice', (tester) async {
    final host = await pumpWithPlayer(
      tester,
      const PlaybackNoticeListener(child: Text('page')),
    );
    await tester.pump();
    await host.run(tester, host.h.c.previous);
    await settleIo(tester);
    expect(find.text('This is the first track'), findsOneWidget);
    // Let the first toast expire (4 s), then raise the same (const) notice.
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
    expect(find.byType(SnackBar), findsNothing);
    await host.run(tester, host.h.c.previous);
    await settleIo(tester);
    expect(find.text('This is the first track'), findsOneWidget);
  });

  group('repeat toast with two root scaffolds', () {
    // On the phone Now Playing is a route above the shell and both have a
    // Scaffold under one messenger, so every toast is built twice.
    late BuildContext context;

    /// Opens the second route and puts a toast fully on screen. A press then
    /// hides it with its exit animation, so the next toasts really queue (a
    /// toast hidden before its first animated frame is gone at once).
    Future<void> pumpWithToast(WidgetTester tester) async {
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navigator,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const Scaffold(),
        ),
      );
      unawaited(
        navigator.currentState!.push(
          MaterialPageRoute<void>(
            builder: (_) => Scaffold(
              body: Builder(
                builder: (c) {
                  context = c;
                  return const SizedBox();
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      showAppSnackBar(context, 'Something else');
      await tester.pumpAndSettle();
      final built = find.byType(SnackBar, skipOffstage: false);
      expect(built, findsNWidgets(2), reason: 'one per root Scaffold');
      expect(
        tester.widget<SnackBar>(built.first).animation!.isCompleted,
        isTrue,
      );
    }

    void show(RepeatMode mode) =>
        showPlaybackNotice(context, RepeatCycled(mode));

    /// The toasts that became visible, in order, until none is left. A skipped
    /// toast is built for one frame at the start of its entrance, where nothing
    /// of it shows, so only a toast that has moved in counts.
    Future<List<String>> visibleToasts(WidgetTester tester) async {
      final seen = <String>[];
      for (var i = 0; i < 300; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        final bar = find.byType(SnackBar);
        if (bar.evaluate().isEmpty) break;
        if (tester.widget<SnackBar>(bar).animation!.value == 0) continue;
        final text = tester.widget<Text>(
          find.descendant(of: bar, matching: find.byType(Text)),
        );
        if (seen.lastOrNull != text.data) seen.add(text.data!);
      }
      expect(find.byType(SnackBar), findsNothing);
      return seen;
    }

    testWidgets('two presses behind a toast leave the last mode', (
      tester,
    ) async {
      await pumpWithToast(tester);
      show(RepeatMode.all);
      show(RepeatMode.one);
      expect(await visibleToasts(tester), [
        'Something else',
        'Repeat: this song',
      ]);
    });

    testWidgets('a toast raised between two presses is shown, not removed', (
      tester,
    ) async {
      await pumpWithToast(tester);
      var closed = 0;
      show(RepeatMode.all);
      showAppSnackBar(
        context,
        'Removed',
        onClosedWithoutAction: () => closed++,
      );
      show(RepeatMode.one);
      expect(await visibleToasts(tester), [
        'Something else',
        'Removed',
        'Repeat: this song',
      ]);
      expect(closed, 1);
    });
  });

  group('repeat toast', () {
    late BuildContext context;

    Future<void> pumpHost(WidgetTester tester) async {
      await pumpWithPlayer(
        tester,
        Builder(
          builder: (c) {
            context = c;
            return const SizedBox();
          },
        ),
        play: false,
      );
    }

    void show(RepeatCycled n) => showPlaybackNotice(context, n);

    Finder text(String t) => find.text(t);

    testWidgets('three quick presses leave the last mode, not a stale one', (
      tester,
    ) async {
      await pumpHost(tester);
      show(const RepeatCycled(RepeatMode.all));
      await tester.pump(const Duration(milliseconds: 100));
      show(const RepeatCycled(RepeatMode.one));
      await tester.pump(const Duration(milliseconds: 100));
      show(const RepeatCycled(RepeatMode.off));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(SnackBar), findsOneWidget);
      expect(text('Repeat: off'), findsOneWidget);
      expect(text('Repeat: whole queue'), findsNothing);
      expect(text('Repeat: this song'), findsNothing);
      // The time restarted with the last press: still there after 3.5 s.
      await tester.pump(const Duration(milliseconds: 3500));
      expect(text('Repeat: off'), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.byType(SnackBar), findsNothing, reason: 'no stale toast');
    });

    testWidgets('a repeat toast queued behind another is skipped when a '
        'newer one is queued too', (tester) async {
      await pumpHost(tester);
      showAppSnackBar(context, 'Something else');
      // Fully on screen: hiding it then runs its exit animation, so the
      // presses really queue behind it.
      await tester.pumpAndSettle();
      show(const RepeatCycled(RepeatMode.all));
      show(const RepeatCycled(RepeatMode.one));
      final shown = <String>[];
      for (var i = 0; i < 300; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        final bar = find.byType(SnackBar);
        if (bar.evaluate().isEmpty) break;
        // A skipped toast is built for a frame at animation value 0.
        if (tester.widget<SnackBar>(bar).animation!.value == 0) continue;
        final t = tester
            .widget<Text>(find.descendant(of: bar, matching: find.byType(Text)))
            .data!;
        if (shown.lastOrNull != t) shown.add(t);
      }
      expect(shown, ['Something else', 'Repeat: this song']);
    });

    testWidgets('a toast queued behind the repeat toast still completes', (
      tester,
    ) async {
      await pumpHost(tester);
      var closed = 0;
      show(const RepeatCycled(RepeatMode.all));
      await tester.pump(const Duration(milliseconds: 400));
      // A removal toast: commits its work when it closes unanswered.
      showAppSnackBar(
        context,
        'Removed',
        actionLabel: 'Undo',
        onAction: () {},
        onClosedWithoutAction: () => closed++,
      );
      show(const RepeatCycled(RepeatMode.one));
      show(const RepeatCycled(RepeatMode.off));
      await tester.pump(const Duration(milliseconds: 400));
      show(const RepeatCycled(RepeatMode.all));
      await tester.pump(const Duration(seconds: 5));
      await tester.pump(const Duration(seconds: 5));
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(closed, 1, reason: 'its completion ran, it was not dropped');
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('a toast waiting in the queue is not lost by a repeat notice', (
      tester,
    ) async {
      await pumpHost(tester);
      var closed = 0;
      showAppSnackBar(context, 'First');
      await tester.pump(const Duration(milliseconds: 400));
      final messenger = ScaffoldMessenger.of(context);
      // Queued, not on screen: it waits behind "First".
      unawaited(
        messenger
            .showSnackBar(const SnackBar(content: Text('Queued removal')))
            .closed
            .then((_) => closed++),
      );
      show(const RepeatCycled(RepeatMode.all));
      show(const RepeatCycled(RepeatMode.one));
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(seconds: 5));
      }
      await tester.pumpAndSettle();
      expect(closed, 1);
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('Undo shows only when the notice has one, and runs it', (
      tester,
    ) async {
      await pumpHost(tester);
      show(const RepeatCycled(RepeatMode.all));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Undo'), findsNothing);

      var undone = 0;
      show(RepeatCycled(RepeatMode.off, undo: () async => undone++));
      await tester.pumpAndSettle();
      expect(text('Repeat: off'), findsOneWidget);
      await tester.tap(find.text('Undo'));
      await tester.pump();
      expect(undone, 1);
    });

    testWidgets('an undo that fails does not throw into the tap', (
      tester,
    ) async {
      await pumpHost(tester);
      show(
        RepeatCycled(
          RepeatMode.off,
          undo: () async => throw StateError('the player is gone'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Undo'));
      await tester.pump();
      expect(tester.takeException(), isNull);
    });
  });

  group('dropped repeat count notice', () {
    testWidgets('shows snackbar and action applies the count', (tester) async {
      late BuildContext context;
      await pumpWithPlayer(
        tester,
        Builder(
          builder: (c) {
            context = c;
            return const SizedBox.shrink();
          },
        ),
      );
      var applied = 0;
      showPlaybackNotice(
        context,
        RepeatCountDropped(2, apply: () async => applied++),
      );
      await tester.pumpAndSettle();
      expect(find.text('Song changed, repeat not set'), findsOneWidget);
      expect(find.text('Repeat this song'), findsOneWidget);
      await tester.tap(find.text('Repeat this song'));
      await tester.pump();
      expect(applied, 1);
    });

    testWidgets('a failing repeat-current action does not throw into the tap', (
      tester,
    ) async {
      late BuildContext context;
      await pumpWithPlayer(
        tester,
        Builder(
          builder: (c) {
            context = c;
            return const SizedBox.shrink();
          },
        ),
      );
      showPlaybackNotice(
        context,
        RepeatCountDropped(2, apply: () async => throw StateError('disposed')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Song changed, repeat not set'), findsOneWidget);
      await tester.tap(find.text('Repeat this song'));
      await tester.pump();
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'failure skip with a repeat count keeps the failure text on screen',
      (tester) async {
        final host = await pumpWithPlayer(
          tester,
          const PlaybackNoticeListener(child: Text('page')),
          play: false,
        );
        await host.run(tester, host.h.playUnasked);
        await tester.pump();
        await host.run(tester, () => host.h.c.setRepeatTimes(2));
        await host.run(
          tester,
          () async =>
              host.h.engine.emit(EngineFailed(host.h.loadedToken, 'bad file')),
        );
        await settleIo(tester);
        await tester.pumpAndSettle();

        expect(
          find.text('Skipped “T0”: Hilody can’t read the file yet'),
          findsOneWidget,
        );
        expect(find.text('Song changed, repeat not set'), findsNothing);
        expect(find.text('Repeat this song'), findsNothing);
        final repeatTimes = await tester.runAsync(
          () async => (await host.h.c.queueView.first).repeatTimes,
        );
        expect(repeatTimes, 0);
      },
    );
  });

  testWidgets('the stop notice is not held back by the skips before it', (
    tester,
  ) async {
    final host = await pumpWithPlayer(
      tester,
      const PlaybackNoticeListener(child: Text('page')),
      play: false,
    );
    // An unasked song: its failure is skipped, so a skip bar comes first.
    await host.run(tester, host.h.playUnasked);
    await tester.pump();
    Future<void> fail() async {
      host.h.engine.emit(EngineFailed(host.h.loadedToken, 'bad file'));
      await host.h.settle();
    }

    await host.run(tester, fail);
    await settleIo(tester);
    await tester.pump(const Duration(seconds: 1));
    expect(find.textContaining('Skipped'), findsOneWidget);
    // Two more while the first bar is on screen, with no frame between them.
    await host.run(tester, () async {
      await fail();
      await fail();
    });
    await settleIo(tester);
    // Past the slide of the bars, well before a skip bar's 4 s.
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 400));
    }

    expect(
      find.text('3 songs in a row couldn’t play: paused.'),
      findsOneWidget,
    );
    expect(find.textContaining('Skipped'), findsNothing);
    expect(find.text('Next song'), findsOneWidget);
  });
}
