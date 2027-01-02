import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/library/state/play/play_requests.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/online/domain/contract/online_card.dart';
import 'package:hilody/src/online/domain/match/play_result.dart';
import 'package:hilody/src/online/state/match/match_states.dart';
import 'package:hilody/src/online/ui/match/change_version.dart';
import 'package:hilody/src/online/ui/match/playable_ids.dart';
import 'package:hilody/src/playback/domain/now_playing.dart';
import 'package:hilody/src/library/ui/menus/menu_actions.dart';
import 'package:hilody/src/playback/state/now_playing_panel.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/library/state/browse/song_list_providers.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/async_settle.dart';
import '../tracks/tracks_test_support.dart' show track;
import 'match_fakes.dart';
import 'view_only_env.dart';

const _song = OnlineCard(
  kind: OnlineCardKind.track,
  id: 'hello',
  title: 'Hello',
  artist: 'Adele',
  duration: Duration(milliseconds: 200000),
);

AppLocalizations get _en => lookupAppLocalizations(const Locale('en'));

void main() {
  Future<ViewOnlyEnv> open(WidgetTester tester) async {
    final env = (await tester.runAsync(ViewOnlyEnv.open))!;
    addTearDown(env.db.close);
    return env;
  }

  /// A button that runs [press] with the context of a page.
  Future<ProviderContainer> pump(
    WidgetTester tester,
    ViewOnlyEnv env,
    Future<void> Function(BuildContext context) press, {
    List<Override> extra = const [],
  }) async {
    final container = ProviderContainer(
      retry: (_, _) => null,
      overrides: [...env.overrides, ...extra],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: buildHilodyTheme(brightness: Brightness.light),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => press(context),
                child: const Text('go'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('go'));
    await settleIo(tester, andSettle: false);
    return container;
  }

  testWidgets(
    'the rows written are the version, none of the view-only source',
    (tester) async {
      final env = await open(tester);
      List<TrackId>? ids;
      final container = await pump(
        tester,
        env,
        (context) async => ids = await playableIdsOf(context, env.info, _song),
      );
      // A later play does not give a save up.
      container.read(playRequestsProvider.notifier).begin();
      env.matcher.lookups.single.answer(const Matched(TrackId(4)));
      await settleIo(tester, andSettle: true);

      expect(ids, [const TrackId(4)]);
      expect(env.matcher.lookups.single.cancelled, isFalse);
      expect(env.commands.calls, isEmpty);
      expect(await tester.runAsync(env.infoTracks), 0);
    },
  );

  testWidgets('not sure: the sheet; closed, nothing is saved', (tester) async {
    final env = await open(tester);
    var done = false;
    List<TrackId>? ids;
    await pump(tester, env, (context) async {
      ids = await playableIdsOf(context, env.info, _song);
      done = true;
    });
    env.matcher.lookups.single.answer(
      Unsure([version(env.yt, 'Hello', ms: 260000)]),
    );
    await settleIo(tester, andSettle: true);
    expect(find.text(_en.onlineMatchChoose), findsOneWidget);

    await tester.tapAt(const Offset(5, 5));
    await settleIo(tester, andSettle: true);

    expect(done, isTrue);
    expect(ids, isNull);
    expect(env.matcher.chosen, isEmpty);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('not sure, but Now Playing is open by then: no sheet over it', (
    tester,
  ) async {
    final env = await open(tester);
    var done = false;
    final container = await pump(tester, env, (context) async {
      await playableIdsOf(context, env.info, _song);
      done = true;
    });
    container.read(nowPlayingPanelProvider.notifier).open();
    env.matcher.lookups.single.answer(
      Unsure([version(env.yt, 'Hello', ms: 260000)]),
    );
    await settleIo(tester, andSettle: true);

    expect(find.text(_en.onlineMatchChoose), findsNothing);
    expect(done, isTrue);
  });

  testWidgets('a pick in that sheet is saved and plays nothing', (
    tester,
  ) async {
    final env = await open(tester);
    List<TrackId>? ids;
    await pump(
      tester,
      env,
      (context) async => ids = await playableIdsOf(context, env.info, _song),
    );
    env.matcher.lookups.single.answer(
      Unsure([version(env.yt, 'Hello (Live)', ms: 260000)]),
    );
    await settleIo(tester, andSettle: true);
    await tester.tap(find.text('Hello (Live)'));
    await settleIo(tester, andSettle: true);

    expect(env.matcher.chosen, hasLength(1));
    expect(ids, [const TrackId(9)]);
    expect(env.commands.calls, isEmpty);
  });

  testWidgets('the menu of a playing version offers to change it', (
    tester,
  ) async {
    final env = await open(tester);
    final track_ = (await tester.runAsync(() => env.remember('hello')))!;
    final other = (await tester.runAsync(
      () async =>
          (await env.writer.upsertCards(env.yt, [track('other')])).single,
    ))!;
    final container = await pump(tester, env, (_) async {});

    Future<String?> headerOf(TrackId id) async =>
        (await tester.runAsync<String?>(() async {
          final load = container.read(trackRowLoaderProvider);
          final info = (await load([id])).single;
          return (await playingVersionMenu(container, _en, info))?.headerNote;
        }));

    expect(
      await headerOf(track_),
      _en.onlineMatchHeadFrom('Apple Music', 'YouTube'),
    );
    expect(await headerOf(other), isNull);
  });

  testWidgets('one version of two songs: the menu is of the one started, in '
      'its own words', (tester) async {
    final env = await open(tester);
    final playing = (await tester.runAsync(() async {
      await env.remember('hello');
      return env.remember('other');
    }))!;
    env.matcher.answers[env.yt] = (
      versions: [version(env.yt, 'Hello (Live)', ms: 260000)],
      failure: null,
    );
    await pump(
      tester,
      env,
      (context) async {
        final container = ProviderScope.containerOf(context);
        container.read(startedSongsProvider)[playing] = (
          key: env.key('hello'),
          wanted: wantedSong,
        );
        final load = container.read(trackRowLoaderProvider);
        final info = (await load([playing])).single;
        final menu = await playingVersionMenu(container, _en, info);
        if (!context.mounted) return;
        await (menu!.row.action! as RunAction).run(context);
      },
      extra: [
        nowPlayingProvider.overrideWith((ref) => const Stream.empty()),
        playNowProvider.overrideWithValue((id, {replacing}) async {}),
      ],
    );
    await settleIo(tester, rounds: 10, andSettle: true);

    // The version itself is called "Shape of You".
    expect(find.text('“Hello” · Adele · 3:20'), findsOneWidget);

    await tester.tap(find.text('Hello (Live)'));
    await settleIo(tester, andSettle: true);
    expect(env.matcher.chosenKeys, [env.key('hello')]);
  });

  for (final (what, fails) in [
    ('something else is started while the pick is written', false),
    ('the pick cannot be written', true),
  ]) {
    testWidgets('$what: the queue stays', (tester) async {
      final env = await open(tester);
      final swaps = <TrackId>[];
      env.matcher
        ..chooseGate = Completer<void>()
        ..chooseError = fails ? StateError('disk') : null
        ..answers[env.yt] = (
          versions: [version(env.yt, 'Hello (Live)', ms: 260000)],
          failure: null,
        );
      final container = await pump(
        tester,
        env,
        (context) => changeVersion(
          ProviderScope.containerOf(context),
          context,
          env.key('hello'),
          wantedSong,
        ),
        extra: [
          nowPlayingProvider.overrideWith((ref) => const Stream.empty()),
          playNowProvider.overrideWithValue((id, {replacing}) async {
            swaps.add(id);
          }),
        ],
      );
      await settleIo(tester, andSettle: true);
      await tester.tap(find.text('Hello (Live)'));
      await settleIo(tester);
      if (!fails) {
        (container.read(playOverrulesProvider) as ValueNotifier<int>).value++;
      }
      env.matcher.chooseGate!.complete();
      await settleIo(tester, andSettle: true);

      expect(swaps, isEmpty);
      expect(
        find.text(_en.libraryPlayFailed),
        fails ? findsOneWidget : findsNothing,
      );
    });
  }

  testWidgets('a new pick for the playing version takes its queue entry', (
    tester,
  ) async {
    final env = await open(tester);
    final playing = (await tester.runAsync(() => env.remember('hello')))!;
    final swaps = <(TrackId, int?)>[];
    env.matcher.answers[env.yt] = (
      versions: [version(env.yt, 'Hello (Live)', ms: 260000)],
      failure: null,
    );
    await pump(
      tester,
      env,
      (context) async {
        final container = ProviderScope.containerOf(context);
        container.listen(nowPlayingProvider, (_, _) {});
        await Future<void>.delayed(Duration.zero);
        if (!context.mounted) return;
        await changeVersion(container, context, env.key('hello'), wantedSong);
      },
      extra: [
        nowPlayingProvider.overrideWith(
          (ref) => Stream.value(NowPlaying(entryId: 31, trackId: playing)),
        ),
        playNowProvider.overrideWithValue((id, {replacing}) async {
          swaps.add((id, replacing));
        }),
      ],
    );
    await tester.pump(const Duration(milliseconds: 1));
    await settleIo(tester, andSettle: true);
    expect(find.text(_en.onlineMatchChange), findsOneWidget);

    await tester.tap(find.text('Hello (Live)'));
    await settleIo(tester, andSettle: true);

    expect(swaps, [(const TrackId(9), 31)]);
  });
}
