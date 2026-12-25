import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/domain/lyrics.dart';
import 'package:hilody/src/lyrics/domain/lyrics_status.dart';
import 'package:hilody/src/lyrics/domain/online/lyrics_source.dart';
import 'package:hilody/src/lyrics/domain/online/online_lyrics_ref.dart';
import 'package:hilody/src/lyrics/domain/online/online_rows.dart';
import 'package:hilody/src/lyrics/domain/online/online_text.dart';
import 'package:hilody/src/lyrics/domain/online/playing_run.dart';
import 'package:hilody/src/lyrics/domain/online/playing_source_info.dart';
import 'package:hilody/src/lyrics/domain/online/source_item.dart';

final _now = DateTime.utc(2026, 11, 23, 12);
const _item = SourceItem(installId: 'own', account: null, itemId: 'i1');
const _synced = OnlineText([LyricLine(Duration.zero, 'x')], synced: true);
const _plain = OnlineText([LyricLine(Duration.zero, 'x')], synced: false);

LyricsSource _source({bool on = true, SourceProblem? problem}) => LyricsSource(
  id: 'own',
  name: 'Own',
  version: 1,
  origin: LyricsSourceOrigin.repo,
  enabled: on,
  problem: problem,
  item: _item,
);

OnlineCacheEntry _row({
  bool found = true,
  OnlineText? text = _synced,
  bool instrumental = false,
  DateTime? at,
}) => OnlineCacheEntry(
  providerId: 'own',
  fetchedAt: at ?? _now,
  found: found,
  remoteId: 'i1',
  text: text,
  instrumental: instrumental,
);

OnlinePick _pin({OnlineText? text = _plain, String id = 'own'}) =>
    OnlinePick(providerId: id, providerName: 'N', remoteId: 'i1', text: text);

PlayingSourceInfo _info({
  LyricsSource? source,
  PlayingRun? run,
  List<OnlineCacheEntry> cache = const [],
  OnlinePick? pin,
  TrackLyrics shown = const LyricsNone(),
}) => playingSourceInfo(
  source: source ?? _source(),
  run: run,
  cache: cache,
  pin: pin,
  shown: shown,
  now: _now,
  duration: const Duration(seconds: 200),
);

LyricsShown _shownFrom(String id, {bool synced = true}) => LyricsShown(
  Lyrics(
    lines: const [LyricLine(Duration.zero, 'x')],
    synced: synced,
    origin: LyricsOrigin.online,
    online: OnlineLyricsRef(
      providerId: id,
      providerName: 'N',
      remoteId: 'i1',
      how: OnlineHow.auto,
    ),
  ),
);

void main() {
  test('running wins over everything', () {
    final i = _info(
      run: PlayingRun(
        running: true,
        failure: PlayingRunFailure.network,
        failureOn: _source(),
      ),
      cache: [_row()],
    );
    expect(i.state, PlayingRowState.running);
    expect(i.failure, isNull);
  });

  test('found: a result row, also one the track refused', () {
    expect(_info(cache: [_row()]).state, PlayingRowState.found);
    expect(
      _info(
        cache: [_row()],
        run: PlayingRun(
          failure: PlayingRunFailure.network,
          failureOn: _source(),
        ),
      ).state,
      PlayingRowState.found,
    );
  });

  test('found: a usable pin of the source; another source pin is not', () {
    expect(_info(pin: _pin()).state, PlayingRowState.found);
    expect(_info(pin: _pin(id: 'other')).state, PlayingRowState.notAsked);
    expect(_info(pin: _pin(text: null)).state, PlayingRowState.notAsked);
  });

  test('missed: a fresh miss; an old one is not asked any more', () {
    expect(
      _info(cache: [_row(found: false, text: null)]).state,
      PlayingRowState.missed,
    );
    expect(
      _info(
        cache: [
          _row(
            found: false,
            text: null,
            at: _now.subtract(const Duration(days: 15)),
          ),
        ],
      ).state,
      PlayingRowState.notAsked,
    );
  });

  test('failed: the last run failed', () {
    final i = _info(
      run: PlayingRun(
        failure: PlayingRunFailure.rateLimited,
        failureOn: _source(),
      ),
    );
    expect(i.state, PlayingRowState.failed);
    expect(i.failure, PlayingRunFailure.rateLimited);
  });

  test('failed: a problem of the source while its row is on', () {
    for (final (problem, failure) in [
      (SourceProblem.needsConfig, PlayingRunFailure.needsConfig),
      (SourceProblem.broken, PlayingRunFailure.noAnswer),
      (SourceProblem.paused, PlayingRunFailure.rateLimited),
    ]) {
      final i = _info(source: _source(problem: problem));
      expect(i.state, PlayingRowState.failed);
      expect(i.failure, failure);
    }
  });

  test('a problem with the row off is plain off', () {
    final i = _info(
      source: _source(on: false, problem: SourceProblem.needsConfig),
    );
    expect(i.state, PlayingRowState.off);
    expect(i.failure, isNull);
  });

  test('a failure beats off', () {
    final i = _info(
      source: _source(on: false),
      run: PlayingRun(
        failure: PlayingRunFailure.network,
        failureOn: _source(on: false),
      ),
    );
    expect(i.state, PlayingRowState.failed);
  });

  test('off, then not asked', () {
    expect(_info(source: _source(on: false)).state, PlayingRowState.off);
    expect(_info().state, PlayingRowState.notAsked);
  });

  test(
    'selected follows the shown source; kind / instrumental of the shown',
    () {
      final i = _info(shown: _shownFrom('own', synced: false), cache: [_row()]);
      expect(i.selected, isTrue);
      expect(i.kind, LyricsKind.plain);
      expect(
        _info(shown: _shownFrom('other'), cache: [_row()]).selected,
        isFalse,
      );
      expect(_info(cache: [_row()]).selected, isFalse);
      final inst = _info(
        shown: LyricsInstrumental(
          const OnlineLyricsRef(
            providerId: 'own',
            providerName: 'N',
            remoteId: 'i1',
            how: OnlineHow.auto,
          ),
        ),
      );
      expect(inst.selected, isTrue);
      expect(inst.instrumental, isTrue);
    },
  );

  test('the copy a tap gives: the pin first, else the cache row', () {
    expect(_info(pin: _pin(), cache: [_row()]).kind, LyricsKind.plain);
    expect(_info(cache: [_row()]).kind, LyricsKind.synced);
    expect(
      _info(cache: [_row(text: null, instrumental: true)]).instrumental,
      isTrue,
    );
    expect(_info().kind, LyricsKind.plain);
  });

  test('word times in the cache row or in the shown lyrics: karaoke', () {
    const line = LyricLine(
      Duration.zero,
      'x',
      words: [LyricWord(Duration.zero, Duration(seconds: 1), 0, 1)],
    );
    const text = OnlineText([line], synced: true);
    expect(_info(cache: [_row(text: text)]).kind, LyricsKind.karaoke);
    final shown = LyricsShown(
      Lyrics(
        lines: const [line],
        synced: true,
        origin: LyricsOrigin.online,
        online: _shownFrom('own').lyrics.online,
      ),
    );
    expect(_info(shown: shown, cache: [_row()]).kind, LyricsKind.karaoke);
  });

  test('the duration is the track\'s', () {
    expect(_info().duration, const Duration(seconds: 200));
  });

  test('playingFailure: the run first, the problem only with the row on', () {
    expect(playingFailure(_source(), null), isNull);
    expect(
      playingFailure(
        _source(problem: SourceProblem.paused),
        PlayingRun(
          failure: PlayingRunFailure.network,
          failureOn: _source(problem: SourceProblem.paused),
        ),
      ),
      PlayingRunFailure.network,
    );
    expect(
      playingFailure(_source(on: false, problem: SourceProblem.paused), null),
      isNull,
    );
  });

  test('a failure seen on another source value does not count', () {
    final run = PlayingRun(
      failure: PlayingRunFailure.network,
      failureOn: _source(),
    );
    expect(runFailureOf(_source(), run), PlayingRunFailure.network);
    expect(runFailureOf(_source(on: false), run), isNull);
    expect(
      _info(source: _source(on: false), run: run).state,
      PlayingRowState.off,
    );
  });

  test('instrumental only when there is no text', () {
    final withText = OnlineCacheEntry(
      providerId: 'own',
      fetchedAt: _now,
      found: true,
      remoteId: 'i1',
      text: _synced,
      instrumental: true,
    );
    expect(_info(cache: [withText]).instrumental, isFalse);
    expect(_info(cache: [withText]).kind, LyricsKind.synced);
    expect(
      _info(
        pin: const OnlinePick(
          providerId: 'own',
          providerName: 'N',
          remoteId: 'i1',
          text: _plain,
          instrumental: true,
        ),
      ).instrumental,
      isFalse,
    );
  });
}
