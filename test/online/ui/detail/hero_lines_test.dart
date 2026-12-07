import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/l10n/gen/app_localizations.dart';
import 'package:kanaru/src/online/domain/contract/online_card.dart';
import 'package:kanaru/src/online/domain/contract/online_detail.dart';
import 'package:kanaru/src/online/ui/detail/detail_lines.dart';

import 'detail_support.dart' show albumSong;

final _vi = lookupAppLocalizations(const Locale('vi'));
final _en = lookupAppLocalizations(const Locale('en'));

String _line(
  AppLocalizations l10n, {
  DetailHeader head = const DetailHeader(title: 'After Hours'),
  int rows = 0,
  bool next = false,
  Duration? duration = const Duration(minutes: 3),
}) => albumLine3(
  l10n,
  sourceName: 'Audius',
  header: head,
  rows: [for (var i = 0; i < rows; i++) albumSong(i, duration: duration)],
  hasNext: next,
);

String _playlistLine(
  AppLocalizations l10n, {
  DetailHeader head = const DetailHeader(title: 'Top Hits'),
  int rows = 0,
  bool next = false,
}) => playlistLine3(
  l10n,
  sourceName: 'Audius',
  header: head,
  rows: [for (var i = 0; i < rows; i++) albumSong(i)],
  hasNext: next,
);

void main() {
  test('playlist line: source and the loaded count, no year, no length', () {
    expect(_playlistLine(_vi, rows: 12), 'Playlist · Audius · 12 bài');
    expect(_playlistLine(_en, rows: 1), 'Playlist · Audius · 1 song');
    expect(
      _playlistLine(
        _vi,
        head: const DetailHeader(title: 'x', year: 2020),
        rows: 3,
      ),
      'Playlist · Audius · 3 bài',
    );
  });

  test('playlist count is N+ while more pages can come', () {
    expect(
      _playlistLine(_vi, rows: 20, next: true),
      'Playlist · Audius · 20+ bài',
    );
  });

  test('playlist line names no count before any row; trackCount wins', () {
    expect(_playlistLine(_vi), 'Playlist · Audius');
    expect(
      _playlistLine(
        _vi,
        head: const DetailHeader(title: 'x', trackCount: 350),
        rows: 20,
        next: true,
      ),
      'Playlist · Audius · 350 bài',
    );
  });

  test('album line: source, year, count, length', () {
    expect(
      _line(_vi, head: const DetailHeader(title: 'x', year: 2020), rows: 8),
      'Album · Audius · 2020 · 8 bài · 24 phút',
    );
    expect(_line(_en, rows: 1), 'Album · Audius · 1 song · 3 min');
  });

  test('N+ while more pages can come, no length for a partial list', () {
    expect(_line(_vi, rows: 5, next: true), 'Album · Audius · 5+ bài');
  });

  test('the length needs every row to have one', () {
    expect(_line(_vi, rows: 3, duration: null), 'Album · Audius · 3 bài');
  });

  test("the plugin's track count wins over the loaded rows", () {
    expect(
      _line(
        _vi,
        head: const DetailHeader(title: 'x', trackCount: 14),
        rows: 5,
        next: true,
      ),
      'Album · Audius · 14 bài',
    );
  });

  test('counts from 1000 on use the locale thousands separator', () {
    const head = DetailHeader(title: 'x', trackCount: 2400);
    expect(_line(_vi, head: head), 'Album · Audius · 2.400 bài');
    expect(_line(_en, head: head), 'Album · Audius · 2,400 songs');
    expect(_line(_vi, rows: 1200, next: true), 'Album · Audius · 1.200+ bài');
  });

  test('nothing loaded and no count: only the source part', () {
    expect(_line(_vi), 'Album · Audius');
  });

  test('artist line and the fallback playlist name', () {
    expect(artistLine3(_vi, sourceName: 'Audius'), 'Nghệ sĩ · Audius');
    expect(
      detailFallbackName(_vi, OnlineCardKind.album, 'Audius'),
      'Album · Audius',
    );
    expect(
      detailFallbackName(_en, OnlineCardKind.artist, 'Audius'),
      'Artist · Audius',
    );
  });

  test('an unknown source name leaves the kind alone', () {
    expect(detailFallbackName(_en, OnlineCardKind.playlist, ''), 'Playlist');
    expect(detailFallbackName(_en, OnlineCardKind.playlist, '  '), 'Playlist');
  });
}
