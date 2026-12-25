import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/l10n/gen/app_localizations_en.dart';
import 'package:hilody/l10n/gen/app_localizations_vi.dart';
import 'package:hilody/src/lyrics/domain/lyrics_status.dart';
import 'package:hilody/src/lyrics/domain/online/lookup_outcome.dart';
import 'package:hilody/src/lyrics/state/playing_lyrics_providers.dart';
import 'package:hilody/src/lyrics/ui/now_playing_lyric_state.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/playback/domain/playable.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'lyrics_ui_host.dart';
import 'online/online_ui_overrides.dart';

typedef _Row = ({
  String name,
  TrackLyrics lyrics,
  IconData? icon,
  LyricTapTarget target,
  (String, String?) vi,
  (String, String?) en,
});

LyricsLookupFailed _failed(LookupFailReason reason) => LyricsLookupFailed(
  reason: reason,
  asked: 1,
  retryAt: DateTime(2030, 1, 1, 21, 5),
);

final List<_Row> _rows = [
  (
    name: 'loading',
    lyrics: const LyricsLoading(),
    icon: null,
    target: LyricTapTarget.lyricsScreen,
    vi: ('', null),
    en: ('', null),
  ),
  (
    name: 'synced lyrics',
    lyrics: LyricsShown(syncedLyrics(2)),
    icon: null,
    target: LyricTapTarget.lyricsScreen,
    vi: ('', null),
    en: ('', null),
  ),
  (
    name: 'lyrics without times',
    lyrics: LyricsShown(plainLyrics(2)),
    icon: KIcons.lyrics,
    target: LyricTapTarget.lyricsScreen,
    vi: ('Lời không chạy theo bài', 'Xem cả lời'),
    en: ('Lyrics don’t follow the song', 'Show all'),
  ),
  (
    name: 'searching',
    lyrics: const LyricsSearching(2),
    icon: null,
    target: LyricTapTarget.lyricsScreen,
    vi: ('Đang tìm lời…', null),
    en: ('Searching for lyrics…', null),
  ),
  (
    name: 'not found',
    lyrics: const LyricsNotFound(asked: 2, off: 1),
    icon: KIcons.search,
    target: LyricTapTarget.choice,
    vi: ('Đã tìm, không thấy lời', 'Tìm thêm'),
    en: ('Searched, no lyrics found', 'Search more'),
  ),
  (
    name: 'every source off',
    lyrics: const LyricsNotFound(asked: 0, off: 2),
    icon: KIcons.lyrics,
    target: LyricTapTarget.choice,
    vi: ('Nguồn lời đang tắt', 'Tìm thêm'),
    en: ('Lyrics sources are off', 'Search more'),
  ),
  (
    name: 'automatic search off',
    lyrics: const LyricsNone(),
    icon: KIcons.lyrics,
    target: LyricTapTarget.searchOnce,
    vi: ('Chưa có lời trong máy', 'Tìm trực tuyến'),
    en: ('No lyrics on this device', 'Search online'),
  ),
  for (final reason in [
    LyricsNoneReason.notSearchable,
    LyricsNoneReason.notPlaying,
  ])
    (
      name: reason.name,
      lyrics: LyricsNone(reason: reason),
      icon: null,
      target: LyricTapTarget.lyricsScreen,
      vi: ('Không có lời', null),
      en: ('No lyrics', null),
    ),
  (
    name: 'no readable file',
    lyrics: const LyricsUnavailable(UnplayableReason.unknownTrack),
    icon: null,
    target: LyricTapTarget.lyricsScreen,
    vi: ('Không có lời', null),
    en: ('No lyrics', null),
  ),
  (
    name: 'network failure',
    lyrics: _failed(LookupFailReason.network),
    icon: KIcons.errorCircle,
    target: LyricTapTarget.retry,
    vi: ('Lỗi mạng khi tìm lời', 'Thử lại'),
    en: ('Network error while searching', 'Try again'),
  ),
  (
    name: 'no answer',
    lyrics: _failed(LookupFailReason.noAnswer),
    icon: KIcons.errorCircle,
    target: LyricTapTarget.retry,
    vi: ('Nguồn lời không trả lời', 'Thử lại'),
    en: ('Lyrics sources didn’t answer', 'Try again'),
  ),
  (
    name: 'needs configuration',
    lyrics: _failed(LookupFailReason.needsConfig),
    icon: KIcons.errorCircle,
    target: LyricTapTarget.settings,
    vi: ('Nguồn lời cần cấu hình', 'Mở cài đặt'),
    en: ('Lyrics sources need setup', 'Open settings'),
  ),
  (
    name: 'paused',
    lyrics: LyricsLookupPaused(DateTime(2030, 1, 1, 21, 5)),
    icon: KIcons.clock,
    target: LyricTapTarget.lyricsScreen,
    vi: ('Nguồn lời đang bận · thử lại 21:05', null),
    en: ('Lyrics sources are busy · retry at 21:05', null),
  ),
  for (final missed in [null, 'ZingMP3'])
    (
      name: missed == null ? 'no source' : 'no source, the own one missed',
      lyrics: LyricsNoSource(missedAt: missed),
      icon: KIcons.extension,
      target: LyricTapTarget.store,
      vi: ('Chưa cài nguồn lời trực tuyến', 'Cài'),
      en: ('No online lyrics source yet', 'Install'),
    ),
  (
    name: 'instrumental',
    lyrics: LyricsInstrumental(onlineLyrics().online!),
    icon: KIcons.songs,
    target: LyricTapTarget.choice,
    vi: ('Bài nhạc không lời', 'Không phải?'),
    en: ('Instrumental song', 'Not instrumental?'),
  ),
  (
    name: 'turned off',
    lyrics: const LyricsOff(null),
    icon: KIcons.lyricsOff,
    target: LyricTapTarget.turnOn,
    vi: ('Đã tắt lời cho bài này', 'Bật'),
    en: ('Lyrics are off for this song', 'Turn on'),
  ),
];

void main() {
  for (final row in _rows) {
    test('${row.name}: words, icon and target', () {
      final playing = PlayingLyrics(
        entryId: 1,
        trackId: const TrackId(1),
        lyrics: row.lyrics,
      );
      for (final (AppLocalizations l10n, words) in [
        (AppLocalizationsVi(), row.vi),
        (AppLocalizationsEn(), row.en),
      ]) {
        final state = NowPlayingLyricState.of(l10n, playing);
        expect((state.text, state.action), words);
        expect(state.hideable, words.$1.isNotEmpty);
        expect(state.icon, row.icon);
        expect(state.target, row.target);
        expect(state.searching, row.lyrics is LyricsSearching);
        // The rows never name a plugin.
        expect(state.text, isNot(contains('NetEase')));
        expect(state.text, isNot(contains('ZingMP3')));
      }
    });
  }

  test('the title of every state is its sentence, without the retry time', () {
    final vi = AppLocalizationsVi();
    for (final row in _rows) {
      expect(
        lyricStateTitle(vi, row.lyrics),
        row.lyrics is LyricsLookupPaused ? 'Nguồn lời đang bận' : row.vi.$1,
        reason: row.name,
      );
    }
  });

  test('nothing loaded is empty and no button', () {
    final state = NowPlayingLyricState.of(
      AppLocalizationsEn(),
      PlayingLyrics.none,
    );
    expect(state.hideable, isFalse);
    expect(state.text, isEmpty);
    expect(state.action, isNull);
    expect(state.target, LyricTapTarget.none);
  });
}
