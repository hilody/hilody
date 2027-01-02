import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart' show StateProvider;
import 'package:hilody/src/media/domain/remote_sources.dart';
import 'package:hilody/src/plugins/state/remote_sources_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/state/play/play_requests.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/online/data/tracks/online_track_writer.dart';
import 'package:hilody/src/online/domain/failure/online_failure.dart';
import 'package:hilody/src/online/domain/match/play_result.dart';
import 'package:hilody/src/online/state/match/match_states.dart';
import 'package:hilody/src/online/state/source/playing_sources_provider.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';

import '../../support/fake_playback_commands.dart';
import 'match_fakes.dart';

const PlayKey _a = (installId: 'view', itemId: 'a');
const PlayKey _b = (installId: 'view', itemId: 'b');

RemoteSources _installed({required bool live}) => RemoteSources({
  _a.installId: RemoteSourceEntry(
    name: 'Apple Music',
    live: live,
    account: null,
    locked: false,
  ),
});

final _sources = StateProvider<RemoteSources>((_) => _installed(live: true));

void main() {
  late FakeMatcher matcher;
  late FakePlaybackCommands commands;
  late ProviderContainer container;
  late ValueNotifier<int> overrules;

  setUp(() {
    matcher = FakeMatcher();
    commands = FakePlaybackCommands();
    overrules = ValueNotifier(0);
    container = ProviderContainer(
      overrides: [
        playMatcherProvider.overrideWithValue(matcher),
        playbackCommandsProvider.overrideWithValue(commands),
        playOverrulesProvider.overrideWithValue(overrules),
        playingSourcesProvider.overrideWithValue(AsyncData([playingRow('yt')])),
        remoteSourcesProvider.overrideWith((ref) => ref.watch(_sources)),
      ],
    );
    addTearDown(container.dispose);
  });

  MatchController controller() =>
      container.read(matchControllerProvider.notifier);
  MatchEntry? entry(PlayKey key) =>
      container.read(matchControllerProvider)[key];

  Future<MatchOutcome> tap(PlayKey key) =>
      controller().play(key, wantedSong, sourceName: 'Apple Music');

  List<TrackId> played() => [for (final c in commands.calls) ...c.tracks];

  test('a sure version plays alone, under the tapped source', () async {
    final outcome = tap(_a);
    expect(entry(_a), isA<MatchFinding>());
    await pumpEventQueue();
    // Nothing touches the player before there is a version.
    expect(commands.calls, isEmpty);
    matcher.lookups.single.answer(const Matched(TrackId(1)));
    expect(await outcome, isA<MatchPlayed>());
    expect(matcher.lookups.single.sources, ['yt']);
    final call = commands.calls.single as PlayTracksCall;
    expect(call.tracks, [const TrackId(1)]);
    expect(call.context.label, 'Apple Music');
    expect(entry(_a), isNull);
  });

  test('a removed source takes what was learnt about its songs', () async {
    final asked = tap(_a);
    await pumpEventQueue();
    matcher.lookups.single.answer(Unsure([version('yt', 'Hello', ms: 260000)]));
    await asked;
    expect(entry(_a), isA<MatchPending>());

    container.read(_sources.notifier).state = _installed(live: false);
    await pumpEventQueue();

    expect(entry(_a), isNull);
  });

  test('B while A is looked up: A is cancelled and only B plays', () async {
    final first = tap(_a);
    await pumpEventQueue();
    final second = tap(_b);
    expect(matcher.lookups[0].cancelled, isTrue);
    // At once, not when A's answer arrives.
    expect(entry(_a), isNull);
    await pumpEventQueue();
    matcher.lookups[1].answer(const Matched(TrackId(2)));
    matcher.lookups[0].answer(const Matched(TrackId(1)));
    expect(await first, isA<MatchIgnored>());
    expect(await second, isA<MatchPlayed>());
    expect(played(), [const TrackId(2)]);
  });

  test('a play started elsewhere keeps the queue', () async {
    final outcome = tap(_a);
    await pumpEventQueue();
    container.read(playRequestsProvider.notifier).begin();
    expect(matcher.lookups.single.cancelled, isTrue);
    expect(entry(_a), isNull);
    matcher.lookups.single.answer(const Matched(TrackId(1)));
    expect(await outcome, isA<MatchIgnored>());
    expect(commands.calls, isEmpty);
  });

  test('what the player overrules is given up at once', () async {
    final outcome = tap(_a);
    await pumpEventQueue();
    overrules.value++;
    expect(matcher.lookups.single.cancelled, isTrue);
    expect(entry(_a), isNull);
    matcher.lookups.single.answer(const Matched(TrackId(1)));
    expect(await outcome, isA<MatchIgnored>());
    expect(commands.calls, isEmpty);
  });

  test('a second tap on the same song is not a second lookup', () async {
    final first = tap(_a);
    expect(await tap(_a), isA<MatchIgnored>());
    await pumpEventQueue();
    matcher.lookups.single.answer(const Matched(TrackId(1)));
    expect(await first, isA<MatchPlayed>());
    expect(played(), [const TrackId(1)]);
  });

  test('an unsure song asks, and asks again without looking', () async {
    final versions = [version('yt', 'Hello', ms: 260000)];
    final outcome = tap(_a);
    await pumpEventQueue();
    matcher.lookups.single.answer(Unsure(versions));
    expect((await outcome as MatchAsk).versions, versions);
    expect(commands.calls, isEmpty);
    expect((await tap(_a) as MatchAsk).versions, versions);
    expect(matcher.lookups, hasLength(1));
  });

  test('a source that failed never makes the song "not found"', () async {
    const failed = {'yt': OnlineFailure(OnlineFailureKind.server)};
    final outcome = tap(_a);
    await pumpEventQueue();
    matcher.lookups.single.answer(const NotFound(failed: failed));
    expect((await outcome as MatchAsk).failed, failed);
    expect(entry(_a), isNull);
  });

  test('a source that changed under the write cannot play', () async {
    final outcome = tap(_a);
    await pumpEventQueue();
    matcher.lookups.single.answer(
      const NotFound(
        failed: {'yt': OnlineFailure(OnlineFailureKind.pluginChanged)},
      ),
    );
    expect(await outcome, isA<MatchError>());
    expect(commands.calls, isEmpty);
  });

  test('a picked version is stored, then played', () async {
    final picked = version('yt', 'Hello').item;
    final outcome = await controller().choose(
      _a,
      picked,
      sourceName: 'Apple Music',
    );
    expect(outcome, isA<MatchPlayed>());
    expect(matcher.chosen, [picked]);
    expect(played(), [const TrackId(9)]);
  });

  test('a pick stored after a newer play is not played', () async {
    final outcome = controller().choose(
      _a,
      version('yt', 'Hello').item,
      sourceName: 'Apple Music',
    );
    container.read(playRequestsProvider.notifier).begin();
    expect(await outcome, isA<MatchIgnored>());
    expect(matcher.chosen, hasLength(1));
    expect(commands.calls, isEmpty);
  });

  test('a refused write says so and keeps the queue', () async {
    matcher.chooseError = const OnlineWriteRefused('plugin changed');
    final outcome = await controller().choose(
      _a,
      version('yt', 'Hello').item,
      sourceName: 'Apple Music',
    );
    expect(outcome, isA<MatchError>());
    expect(commands.calls, isEmpty);
  });
}
