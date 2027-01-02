import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations_en.dart';
import 'package:hilody/src/online/state/match/list_feeder.dart';
import 'package:hilody/src/shell/ui/match_notice_listener.dart';
import 'package:hilody/src/shell/ui/playback_notice_listener.dart';
import 'package:material_ui/material_ui.dart';

import '../online/match/list_feeder_support.dart' show song;
import '../playback/support/ui_host.dart';
import '../support/async_settle.dart';

class _Feeder implements ListFeeder {
  final told = StreamController<FeedNotice>.broadcast();

  @override
  bool waiting = false;

  @override
  Stream<FeedNotice> get notices => told.stream;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  final l10n = AppLocalizationsEn();
  late _Feeder feeder;
  setUp(() => feeder = _Feeder());

  testWidgets('each notice of a list has its words', (tester) async {
    await pumpWithPlayer(
      tester,
      const MatchNoticeListener(child: Text('page')),
      play: false,
      overrides: [listFeederProvider.overrideWithValue(feeder)],
    );
    for (final (notice, text, choose) in [
      (
        FeedSkipped(1, unsure: song(0)),
        l10n.onlineMatchSkippedUnsure('Hello'),
        true,
      ),
      (const FeedSkipped(2), l10n.onlineMatchSkippedMany(2), false),
      (const FeedStopped(), l10n.onlineMatchListStopped, false),
      (const FeedOffline(), l10n.onlineOfflineTitle, false),
      (const FeedNoPlayer(), l10n.onlineMatchNoPlayerTitle, false),
    ]) {
      feeder.told.add(notice);
      await tester.pumpAndSettle();
      expect(find.text(text), findsOneWidget);
      expect(
        find.text(l10n.onlineMatchChoose),
        choose ? findsOneWidget : findsNothing,
      );
      ScaffoldMessenger.of(tester.element(find.text('page')))
          .removeCurrentSnackBar();
      await tester.pumpAndSettle();
    }
  });

  for (final waiting in [true, false]) {
    testWidgets('the end of the queue while a list is waiting: $waiting', (
      tester,
    ) async {
      feeder.waiting = waiting;
      final host = await pumpWithPlayer(
        tester,
        const PlaybackNoticeListener(child: Text('page')),
        overrides: [listFeederProvider.overrideWithValue(feeder)],
      );
      await host.run(
        tester,
        () => host.h.c.playTracks(
          [host.h.tracks.first],
          startIndex: 0,
          context: host.h.c.context!,
        ),
      );
      await host.run(tester, host.h.c.next);
      await settleIo(tester);
      await tester.pump(const Duration(milliseconds: 500));
      expect(
        find.text(l10n.onlineMatchFinding),
        waiting ? findsOneWidget : findsNothing,
      );
      expect(
        find.text(l10n.playbackNoticeQueueEnd),
        waiting ? findsNothing : findsOneWidget,
      );
    });
  }
}
