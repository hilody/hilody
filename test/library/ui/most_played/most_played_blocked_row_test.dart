import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/l10n/gen/app_localizations_vi.dart';
import 'package:kanaru/src/media/domain/remote_sources.dart';
import 'package:kanaru/src/plugins/state/remote_sources_provider.dart';

import '../../../support/async_settle.dart';
import '../../../support/blocked_source_support.dart';
import 'most_played_harness.dart';

/// The Most played row of a song whose plugin cannot play it: the count stays,
/// the state follows, the album gives way.
void main() {
  final plays = AppLocalizationsVi().historyMostPlayedPlays(48);

  Future<HistoryHarness> pump(WidgetTester tester, RemoteSources sources) =>
      pumpMostPlayed(
        tester,
        top: topList([
          topEntry(
            1,
            count: 48,
            track: onlineSong(id: 1, title: 'Shape of You'),
          ),
        ]),
        overrides: [remoteSourcesProvider.overrideWithValue(sources)],
      );

  testWidgets('a removed plugin: the count, then the state', (tester) async {
    final h = await pump(tester, removedSources());
    expect(find.text('$plays · Plugin đã gỡ · Audius'), findsOneWidget);
    expect(find.textContaining('Divide'), findsNothing);
    await tester.tap(find.text('Shape of You'));
    await settleIo(tester, rounds: 1);
    expect(find.text('Plugin Audius đã gỡ.'), findsOneWidget);
    expect(h.playback.calls, isEmpty);
  });

  testWidgets('a locked plugin: the count, then Pro', (tester) async {
    await pump(
      tester,
      RemoteSources({'inst-1': sourceEntry('ZingMP3', locked: true)}),
    );
    expect(find.text('$plays · Cần Hilody Pro · ZingMP3'), findsOneWidget);
  });

  testWidgets('a plugin that plays keeps the album', (tester) async {
    await pump(tester, availableSources());
    expect(find.text('$plays · Divide'), findsOneWidget);
  });
}
