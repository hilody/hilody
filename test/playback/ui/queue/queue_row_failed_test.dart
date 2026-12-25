import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations_en.dart';
import 'package:hilody/src/media/domain/cloud_account_states.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/media/domain/track_info.dart';
import 'package:hilody/src/playback/domain/now_playing.dart';
import 'package:hilody/src/playback/domain/play_failure.dart';
import 'package:hilody/src/playback/state/play_failure_providers.dart';
import 'package:hilody/src/playback/state/playback_data_providers.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/playback/ui/queue/queue_list.dart';
import 'package:hilody/src/playback/ui/queue/queue_row_hooks.dart';
import 'package:hilody/src/playback/ui/track_block.dart';
import 'package:hilody/src/playback/ui/track_row_cover.dart';
import 'package:hilody_ui/hilody_ui.dart';

import 'queue_test_support.dart';

final _en = AppLocalizationsEn();

/// Track 4's file is already known to be gone.
class _Infos extends CountingLoader {
  @override
  Future<List<TrackInfo>> call(List<TrackId> ids) async => [
    for (final id in ids)
      id.value == 4
          ? const TrackInfo(
              id: TrackId(4),
              title: 'Levitating',
              status: TrackAvailability.missing,
              relPath: 'a/4.mp3',
            )
          : fakeInfo(id),
  ];
}

void main() {
  /// Rows: 0 and 1 played, 2 current, 3-5 upcoming.
  Future<void> pump(
    WidgetTester tester, {
    required Map<TrackId, PlayFailure> marks,
    bool playing = false,
    CloudAvailability? cloud,
  }) async {
    await pumpFakeQueue(
      tester,
      const QueueList(size: QueueRowSize.mobile),
      view: fakeView(6, current: 2),
      loader: _Infos(),
      playing: playing,
      overrides: [
        playFailuresProvider.overrideWithValue(marks),
        hasCurrentTrackProvider.overrideWithValue(true),
        nowPlayingProvider.overrideWith(
          (ref) => Stream.value(
            NowPlaying(entryId: 3, trackId: const TrackId(2), playing: playing),
          ),
        ),
        if (cloud != null)
          cloudAccountResolverProvider.overrideWithValue(
            (_, info) => info.id.value == 2 || info.id.value == 3
                ? (
                    uid: 'u',
                    kind: 'subsonic',
                    name: 'Navi',
                    availability: cloud,
                    block: null,
                    refreshesSongs: false,
                  )
                : null,
          ),
      ],
    );
    await tester.pump();
  }

  KMediaCard card(WidgetTester t, String title) => t
      .widgetList<KMediaCard>(find.byType(KMediaCard))
      .firstWhere((c) => c.title == title);

  bool marked(WidgetTester t, String title) => t
      .widgetList<TrackRowCover>(
        find.descendant(
          of: find.widgetWithText(KMediaCard, title),
          matching: find.byType(TrackRowCover),
        ),
      )
      .single
      .showMark;

  const missing = PlayFailure(PlayFailureKind.fileMissing);

  testWidgets('a failed row is dimmed and says why', (t) async {
    await pump(t, marks: {const TrackId(3): missing});
    final row = card(t, 'Song 3');
    expect(row.line3, _en.playbackRowFileMissing);
    expect(row.dimmed, isTrue);
    expect(row.broken, isTrue);
    expect(row.semanticsNote, contains(_en.libraryRowCannotPlay));
    expect(card(t, 'Levitating').line3, _en.playbackRowFileMissing);
    expect(card(t, 'Levitating').dimmed, isTrue);
  });

  testWidgets('the current row that stopped keeps its playing look', (t) async {
    await pump(t, marks: {const TrackId(2): missing});
    final row = card(t, 'Song 2');
    expect(row.line3, _en.playbackRowFileMissing);
    expect((row.dimmed, row.broken, row.line3Strong), (false, false, true));
    expect(marked(t, 'Song 2'), isFalse);
  });

  testWidgets('a current row being retried shows no reason', (t) async {
    await pump(t, marks: {const TrackId(2): missing}, playing: true);
    final row = card(t, 'Song 2');
    expect(row.line3, isNot(_en.playbackRowFileMissing));
    expect(row.line3Strong, isFalse);
    expect(marked(t, 'Song 2'), isTrue);
  });

  for (final state in [CloudAvailability.offline, CloudAvailability.gone]) {
    testWidgets('a stopped cloud song is not dimmed (${state.name})', (
      t,
    ) async {
      await pump(t, marks: {const TrackId(2): missing}, cloud: state);
      final here = card(t, 'Song 2');
      expect(
        (here.dimmed, here.broken, here.line3Strong),
        (false, false, true),
      );
      expect(here.line3, contains('Navi'));
      expect(card(t, 'Song 3').dimmed, isTrue);
    });
  }
}
