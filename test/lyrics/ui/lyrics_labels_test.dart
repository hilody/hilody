import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations_en.dart';
import 'package:hilody/l10n/gen/app_localizations_vi.dart';
import 'package:hilody/src/lyrics/domain/lrc_parser.dart';
import 'package:hilody/src/lyrics/domain/lyrics.dart';
import 'package:hilody/src/lyrics/domain/lyrics_status.dart';
import 'package:hilody/src/lyrics/domain/lyrics_summary.dart';
import 'package:hilody/src/lyrics/domain/online/online_lyrics_ref.dart';
import 'package:hilody/src/lyrics/ui/lyrics_labels.dart';
import 'package:hilody/src/lyrics/ui/online/online_labels.dart';
import 'package:hilody/src/lyrics/ui/online/online_source_of.dart';

import 'online/online_ui_overrides.dart' show onlineLyrics;

void main() {
  final en = AppLocalizationsEn();

  test('every summary has a full label, loading and online ones are empty', () {
    // The online summaries get their words with the online lyrics screens.
    const empty = {
      LyricsSummary.loading,
      LyricsSummary.onlineKaraoke,
      LyricsSummary.onlineSynced,
      LyricsSummary.onlinePlain,
      LyricsSummary.instrumental,
      LyricsSummary.searching,
    };
    for (final summary in LyricsSummary.values) {
      final label = lyricsSummaryLabel(en, summary);
      expect(label.isEmpty, empty.contains(summary), reason: '$summary');
    }
  });

  group('lyrics of the playing source and of a lyrics plugin', () {
    final own = onlineLyrics(
      id: 'zing',
      name: 'ZingMP3',
      fromPlaying: true,
      how: OnlineHow.kept,
    );
    final plugin = onlineLyrics(name: 'NetEase');

    test('the shown source knows whether it is the playing one', () {
      expect(onlineShownOf(LyricsShown(own))!.fromPlaying, isTrue);
      expect(onlineShownOf(LyricsShown(plugin))!.fromPlaying, isFalse);
      expect(
        onlineShownOf(LyricsInstrumental(own.online!))!.fromPlaying,
        isTrue,
      );
    });

    test('the button and tooltip say name and kind for both', () {
      expect(lyricsLabelOf(en, LyricsShown(own)), 'ZingMP3 · Synced');
      expect(lyricsLabelOf(en, LyricsShown(plugin)), 'NetEase · Synced');
    });

    test('the menu label of the playing source is its name only', () {
      expect(
        onlineSourceLabel(
          en,
          plugin: 'ZingMP3',
          kind: LyricsKind.synced,
          nameOnly: true,
        ),
        'ZingMP3',
      );
      expect(
        onlineSourceLabel(en, plugin: 'NetEase', kind: LyricsKind.synced),
        'NetEase · Synced',
      );
      // An instrumental result has no kind and no name in the menu.
      expect(
        onlineSourceLabel(
          en,
          plugin: 'ZingMP3',
          kind: LyricsKind.plain,
          instrumental: true,
          nameOnly: true,
        ),
        'Instrumental',
      );
    });

    test('the Vietnamese words of the spec', () {
      final vi = AppLocalizationsVi();
      expect(lyricsLabelOf(vi, LyricsShown(own)), 'ZingMP3 · Đồng bộ');
      expect(
        onlineSourceLabel(
          vi,
          plugin: 'ZingMP3',
          kind: LyricsKind.synced,
          nameOnly: true,
        ),
        'ZingMP3',
      );
    });
  });

  test('the Vietnamese labels of the spec', () {
    final vi = AppLocalizationsVi();
    expect(
      lyricsSummaryLabel(vi, LyricsSummary.tagSynced),
      'Lời trong tag · Đồng bộ',
    );
    expect(lyricsSummaryLabel(vi, LyricsSummary.lrcPlain), 'Tệp .lrc · Thường');
    // Lyrics in the file: word times make "Karaoke", broken ones do not.
    String file(String text, LyricsOrigin origin) =>
        lyricsLabelOf(vi, LyricsShown(parseLyricsText(text, origin)!));
    const words = '[00:01.00]<00:01.00>hel <00:01.50>lo<00:02.00>';
    expect(file(words, LyricsOrigin.tag), 'Lời trong tag · Karaoke');
    expect(file(words, LyricsOrigin.lrc), 'Tệp .lrc · Karaoke');
    const broken =
        '[00:05.00]<00:09.00>a <00:01.00>b<00:10.00>\n'
        '[00:11.00]<00:15.00>c <00:12.00>d<00:16.00>';
    expect(file(broken, LyricsOrigin.tag), 'Lời trong tag · Đồng bộ');
    expect(file(broken, LyricsOrigin.lrc), 'Tệp .lrc · Đồng bộ');
    expect(lyricsSummaryLabel(vi, LyricsSummary.off), 'Tắt lời');
    expect(lyricsSummaryLabel(vi, LyricsSummary.none), 'Không có lời');
  });

  test('a track with no local file reads like one with no lyrics', () {
    expect(
      lyricsSummaryLabel(en, LyricsSummary.unavailable),
      lyricsSummaryLabel(en, LyricsSummary.none),
    );
  });
}
