import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/l10n/gen/app_localizations_en.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/media/domain/remote_track_info.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/media/domain/track_info.dart';
import 'package:hilody/src/online/domain/results/search_place.dart';
import 'package:hilody/src/online/state/results/everywhere_view.dart';
import 'package:hilody/src/playback/state/play_failure_providers.dart';
import 'package:hilody/src/screens/search/ui/everywhere_places.dart';
import 'package:hilody/src/online/domain/failure/online_failure.dart';
import 'package:hilody/src/online/ui/states/failure_style.dart';
import 'package:hilody/src/online/ui/states/online_failure_band.dart';
import 'package:hilody/src/online/ui/states/online_failure_view.dart';
import 'package:hilody/src/playback/domain/play_failure.dart';
import 'package:hilody/src/playback/state/track_info_providers.dart';
import 'package:hilody/src/playback/ui/mini_player_body.dart';
import 'package:hilody/src/playback/ui/track_block.dart';
import 'package:hilody/src/plugins/state/source_problems_provider.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../database/support/test_db.dart';

const _song = RemoteTrackInfo(sourceId: 1, installId: 'i', locator: 'a');

void main() {
  final en = AppLocalizationsEn();
  final calls = <String>[];
  var helped = false;
  setUp(() => helped = false);
  final problem = SourceProblem(
    text: (_) => 'Own sentence',
    shortText: (_) => 'Own words',
    actionLabel: (_) => 'Own action',
    onAction: (_) async {
      calls.add('own');
      return helped;
    },
  );

  Future<ProviderContainer> pump(
    WidgetTester tester,
    Widget child, {
    Brightness brightness = Brightness.light,
    double textScale = 1,
    List<Override> overrides = const [],
  }) async {
    final container = ProviderContainer(overrides: overrides);
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: buildHilodyTheme(brightness: brightness),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: Scaffold(body: child),
        ),
      ),
    );
    return container;
  }

  testWidgets('the error frame shows the words only once attached', (
    tester,
  ) async {
    calls.clear();
    final container = await pump(
      tester,
      OnlineFailureView.serverDown(
        sourceName: 'Audius',
        installId: 'i',
        onRetry: () => calls.add('retry'),
      ),
    );
    expect(find.text(en.onlineServerDownTitle('Audius')), findsOneWidget);
    expect(find.text(en.onlineServerDownMessage), findsOneWidget);

    final problems = container.read(sourceProblemsProvider.notifier);
    // A song's problem is not the page's.
    problems.attach('i', problem, songId: 'a');
    await tester.pump();
    expect(find.text('Own sentence'), findsNothing);

    problems.attach('i', problem);
    await tester.pump();
    expect(find.text('Own words'), findsOneWidget);
    expect(find.text('Own sentence'), findsOneWidget);
    await tester.tap(find.text('Own action'));
    await tester.tap(find.text(en.onlineRetry));
    expect(calls, ['own', 'retry']);

    // Once its action gave what was missing, the frame tries again itself.
    helped = true;
    await tester.tap(find.text('Own action'));
    await tester.pump();
    expect(calls, ['own', 'retry', 'own', 'retry']);

    problems.runStarted('i', 'music.search', {'query': 'q'});
    await tester.pump();
    expect(find.text('Own sentence'), findsNothing);
    expect(find.text(en.onlineServerDownMessage), findsOneWidget);
  });

  testWidgets('dark, 200 % text', (tester) async {
    final container = await pump(
      tester,
      OnlineFailureView.serverDown(
        sourceName: 'Audius',
        installId: 'i',
        onRetry: () {},
      ),
      brightness: Brightness.dark,
      textScale: 2,
    );
    container.read(sourceProblemsProvider.notifier).attach('i', problem);
    await tester.pump();
    expect(find.text('Own action'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('only a failing or silent source may be described', () {
    for (final kind in OnlineFailureKind.values) {
      expect(
        problemInstallId(OnlineFailure(kind), 'i'),
        kind == OnlineFailureKind.server || kind == OnlineFailureKind.timeout
            ? 'i'
            : null,
        reason: kind.name,
      );
    }
  });

  testWidgets('the row line: a busy song only, never a lost network', (
    tester,
  ) async {
    late String busy;
    late String offline;
    final container = await pump(
      tester,
      Consumer(
        builder: (context, ref, _) {
          final l = AppLocalizations.of(context);
          String line(PlayFailureKind kind) {
            final failure = PlayFailure(kind, sourceName: 'Audius');
            return failureBlock(
              l,
              failure,
              problemLine: problemLineOf(ref, failure, _song),
            ).line;
          }

          busy = line(PlayFailureKind.busy);
          offline = line(PlayFailureKind.offline);
          return const SizedBox();
        },
      ),
    );
    expect(busy, en.playbackRowSourceNoAnswer('Audius'));
    container
        .read(sourceProblemsProvider.notifier)
        .attach('i', problem, songId: 'a');
    await tester.pump();
    expect(busy, 'Own words');
    expect(offline, '${en.cloudNetwork} · Audius');
  });

  testWidgets('a failed line of every place says the words and the action', (
    tester,
  ) async {
    calls.clear();
    final container = await pump(
      tester,
      CustomScrollView(
        slivers: [
          EverywherePlaces(
            places: const [
              PlaceStatus(
                PluginPlace('i'),
                PlaceState.failed,
                failure: OnlineFailure(OnlineFailureKind.server),
              ),
            ],
            names: const {'i': 'Audius'},
            clouds: const {},
            single: true,
            onRetry: (_) => calls.add('retry'),
          ),
        ],
      ),
    );
    await tester.pump();
    expect(find.text(en.searchPlaceNoAnswer), findsOneWidget);
    container.read(sourceProblemsProvider.notifier).attach('i', problem);
    await tester.pump();
    expect(find.text(en.searchPlaceNoAnswer), findsNothing);
    expect(find.text('Own words'), findsOneWidget);
    expect(find.text('Own sentence'), findsOneWidget);
    await tester.tap(find.text('Own action'));
    await tester.pump();
    expect(calls, ['own']);
    helped = true;
    await tester.tap(find.text('Own action'));
    await tester.pump();
    expect(calls, ['own', 'own', 'retry']);
  });

  testWidgets('a failed line with no action still says the sentence', (
    tester,
  ) async {
    final container = await pump(
      tester,
      CustomScrollView(
        slivers: [
          EverywherePlaces(
            places: const [
              PlaceStatus(
                PluginPlace('i'),
                PlaceState.failed,
                failure: OnlineFailure(OnlineFailureKind.server),
              ),
            ],
            names: const {'i': 'Audius'},
            clouds: const {},
            single: true,
            onRetry: (_) {},
          ),
        ],
      ),
    );
    container
        .read(sourceProblemsProvider.notifier)
        .attach(
          'i',
          SourceProblem(
            text: (_) => 'Own sentence',
            shortText: (_) => 'Own words',
          ),
        );
    await tester.pump();
    expect(find.text('Own words'), findsOneWidget);
    expect(find.text('Own sentence'), findsOneWidget);
  });

  testWidgets('a song row says the words', (tester) async {
    final db = openTestDb();
    addTearDown(db.close);
    TrackBlock? block;
    final container = await pump(
      tester,
      Consumer(
        builder: (context, ref, _) {
          block = watchTrackBlock(
            ref,
            AppLocalizations.of(context),
            const TrackInfo(
              id: TrackId(1),
              title: 'T',
              status: TrackAvailability.remote,
              relPath: '',
              remote: _song,
            ),
            null,
          );
          return const SizedBox();
        },
      ),
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        playFailuresProvider.overrideWithValue(const {
          TrackId(1): PlayFailure(PlayFailureKind.busy, sourceName: 'Audius'),
        }),
      ],
    );
    expect(block!.line, en.playbackRowSourceNoAnswer('Audius'));
    container
        .read(sourceProblemsProvider.notifier)
        .attach('i', problem, songId: 'a');
    await tester.pump();
    expect(block!.line, 'Own words');
    // Close the tree before the database.
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the band says the words, full and compact', (tester) async {
    for (final compact in [false, true]) {
      final container = await pump(
        tester,
        OnlineFailureBand(
          failure: const OnlineFailure(OnlineFailureKind.server),
          installId: 'i',
          sourceName: 'Audius',
          compact: compact,
          compactMessage: 'Kept rows',
          onRetry: () => calls.add('retry'),
        ),
      );
      calls.clear();
      final own = compact ? 'Kept rows' : en.onlineServerDownMessage;
      expect(find.text(own), findsOneWidget);
      container.read(sourceProblemsProvider.notifier).attach('i', problem);
      await tester.pump();
      expect(find.text(own), findsNothing);
      expect(
        find.text('Own sentence'),
        compact ? findsNothing : findsOneWidget,
      );
      expect(find.text('Own words'), findsOneWidget);
      // Under kept rows the action stands beside the retry.
      expect(find.text('Own action'), compact ? findsOneWidget : findsNothing);
      if (compact) await tester.tap(find.text('Own action'));
      await tester.tap(find.text(en.onlineRetry));
      expect(calls, [if (compact) 'own', 'retry']);
      if (compact) {
        helped = true;
        await tester.tap(find.text('Own action'));
        await tester.pump();
        expect(calls, ['own', 'retry', 'own', 'retry']);
      }
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('the mini player says the words', (tester) async {
    final db = openTestDb();
    addTearDown(db.close);
    final container = await pump(
      tester,
      const MiniPlayerBody(
        trackId: TrackId(1),
        flight: null,
        cardHeight: 72,
        failure: PlayFailure(PlayFailureKind.busy, sourceName: 'Audius'),
      ),
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        trackInfoProvider(const TrackId(1)).overrideWith(
          (ref) => Stream.value(
            const TrackInfo(
              id: TrackId(1),
              title: 'T',
              status: TrackAvailability.remote,
              relPath: '',
              remote: _song,
            ),
          ),
        ),
      ],
    );
    await tester.pump();
    expect(find.text(en.playbackRowSourceNoAnswer('Audius')), findsOneWidget);
    container
        .read(sourceProblemsProvider.notifier)
        .attach('i', problem, songId: 'a');
    await tester.pump();
    expect(find.text('Own words'), findsOneWidget);
    // Close the tree before the database.
    await tester.pumpWidget(const SizedBox());
  });
}
