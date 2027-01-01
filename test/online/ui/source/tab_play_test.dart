import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/online/domain/contract/online_capabilities.dart';
import 'package:hilody/src/online/domain/contract/online_card.dart';
import 'package:hilody/src/online/state/online_data_providers.dart';
import 'package:hilody/src/online/domain/contract/online_page.dart';
import 'package:hilody/src/online/state/search/online_play.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/online/ui/source/tab_page.dart';
import 'package:hilody/src/plugins/state/plugin_store_providers.dart';

import '../../../../packages/hilody_ui/test/support/finders.dart'
    show byIconButton;
import '../online_ui_support.dart' show audius;
import 'source_page_support.dart';

void main() {
  testWidgets('a tap plays the shown rows from the tapped one', (tester) async {
    final play = BrowsePlay();
    await pumpTab(
      tester,
      readyPage(loadedFlat(songs(6))),
      height: 2000,
      play: play,
    );
    await tester.tap(find.text('Starboy 2'));
    await tester.pump();
    expect(play.calls, hasLength(1));
    final call = play.calls.single;
    expect(call.installId, 'audius');
    expect(call.source, 'Audius');
    expect(call.tapped, 2);
    expect(call.cards.map((c) => c.id), [for (var i = 0; i < 6; i++) 's$i']);
    expect(play.shuffles, [false]);
  });

  testWidgets('the queue is the top card and five rows of each list', (
    tester,
  ) async {
    final play = BrowsePlay();
    await pumpTab(
      tester,
      readyPage(
        loadedSections([
          PageSection(
            title: 'Top',
            layout: SectionLayout.top,
            cards: [topSong],
          ),
          listSection('Hot', 8),
        ]),
      ),
      height: 2000,
      play: play,
    );
    await tester.tap(find.text('Starboy 2'));
    await tester.pump();
    final call = play.calls.single;
    expect(call.cards.length, 6);
    expect(call.cards.first.id, 'top');
    expect(call.tapped, 3);
  });

  testWidgets('a song in a shelf of a source tab plays under the plugin', (
    tester,
  ) async {
    final play = BrowsePlay();
    await pumpTab(
      tester,
      readyPage(
        loadedSections([
          PageSection(
            title: 'Videos',
            layout: SectionLayout.shelf,
            cards: songs(3),
          ),
        ]),
      ),
      height: 2000,
      play: play,
      overrides: [
        installedPluginProvider('audius')
            .overrideWithValue(AsyncData(audius())),
        // The row asks what the source offers; there is no plugin store here.
        onlineCapabilitiesProvider('audius')
            .overrideWithValue(const OnlineCapabilities()),
      ],
    );
    await tester.tap(find.text('Blinding Lights 0'));
    await tester.pump();
    expect(play.calls.single.page, isNull);
  });

  testWidgets('play starts at the first row, not shuffled', (tester) async {
    final play = BrowsePlay();
    await pumpTab(tester, readyPage(loadedFlat(songs(5))), play: play);
    await tester.tap(byIconButton('Phát'));
    await tester.pump();
    expect(play.calls.single.tapped, isNull);
    expect(play.shuffles, [false]);
  });

  testWidgets('shuffle plays a shown row with the shuffle flag', (
    tester,
  ) async {
    final play = BrowsePlay();
    // The start row is the one the injected Random picks.
    final expected = math.Random(7).nextInt(5);
    await pumpTab(
      tester,
      readyPage(loadedFlat(songs(5))),
      play: play,
      random: math.Random(7),
    );
    await tester.tap(byIconButton('Phát ngẫu nhiên'));
    await tester.pump();
    expect(play.shuffles, [true]);
    expect(play.calls.single.tapped, expected);
    expect(play.calls.single.cards, hasLength(5));
  });

  testWidgets('the row played from this tab shows the playing look', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await pumpTab(
      tester,
      readyPage(loadedFlat(songs(3))),
      overrides: [
        isCurrentTrackProvider(const TrackId(7)).overrideWithValue(true),
      ],
    );
    expect(find.semantics.byValue('Đang phát'), findsNothing);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(TabPage)),
    );
    container
        .read(playedIdsProvider(BrowseListKey(pageKey, 0)).notifier)
        .record({'s1': const TrackId(7)});
    await tester.pump();
    expect(find.semantics.byValue('Đang phát'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('a shelf card that scrolled off still gets its playing mark', (
    tester,
  ) async {
    final play = _SlowPlay();
    await pumpTab(
      tester,
      readyPage(
        loadedSections([
          PageSection(
            title: 'Shelf',
            layout: SectionLayout.shelf,
            cards: songs(12),
          ),
        ]),
      ),
      play: play,
      // A shelf plays under the plugin's name, so it needs the row.
      overrides: [
        installedPluginProvider('audius')
            .overrideWithValue(AsyncData(audius())),
        onlineCapabilitiesProvider('audius')
            .overrideWithValue(const OnlineCapabilities()),
      ],
    );
    await tester.tap(find.text('Blinding Lights 0'));
    await tester.drag(find.text('Save Your Tears 1'), const Offset(-2000, 0));
    await tester.pumpAndSettle();
    expect(find.text('Blinding Lights 0'), findsNothing);
    play.upsert!({'s0': const TrackId(7)});
    final container = ProviderScope.containerOf(
      tester.element(find.text('Shelf')),
    );
    expect(container.read(playedIdsProvider(const BrowseListKey(pageKey, 0))), {
      's0': const TrackId(7),
    });
  });
}

/// A play whose rows are written when the test says so.
class _SlowPlay extends BrowsePlay {
  void Function(Map<String, TrackId> idsByCard)? upsert;

  @override
  Future<OnlinePlayResult> playFrom(
    String installId,
    String sourceName,
    List<OnlineCard> cards,
    int? tapped, {
    bool shuffle = false,
    OnlinePlayPage? page,
    void Function(Map<String, TrackId> idsByCard)? onUpserted,
    bool Function()? cancelled,
  }) {
    upsert = onUpserted;
    return Completer<OnlinePlayResult>().future;
  }
}
