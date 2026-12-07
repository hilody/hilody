import 'package:flutter/painting.dart' show TextScaler;
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/l10n/gen/app_localizations_en.dart';
import 'package:kanaru/src/online/domain/contract/online_card.dart';
import 'package:kanaru/src/online/ui/rows/online_card_lines.dart';
import 'package:kanaru_ui/kanaru_ui.dart' show KGridCard;

final _l10n = AppLocalizationsEn();

OnlineCard _card(
  OnlineCardKind kind, {
  String? artist,
  List<CardRef> artists = const [],
  String? subtitle,
  String? album,
  int? plays,
  Duration? duration,
}) => OnlineCard(
  kind: kind,
  id: 'id',
  title: 'Title',
  artist: artist,
  artists: artists,
  subtitle: subtitle,
  album: album == null ? null : CardRef(name: album),
  plays: plays,
  duration: duration,
);

({String line2, String? line3}) _lines(
  OnlineCard card, {
  String source = 'Audius',
  bool showPlays = false,
  bool showAlbum = true,
}) => onlineCardLines(
  _l10n,
  card,
  sourceName: source,
  showPlays: showPlays,
  showAlbum: showAlbum,
);

void main() {
  group('track', () {
    const track = OnlineCardKind.track;

    test('line 2 is the artist, else the joined artists, else unknown', () {
      expect(_lines(_card(track, artist: 'Ed Sheeran')).line2, 'Ed Sheeran');
      expect(
        _lines(
          _card(
            track,
            artists: const [
              CardRef(name: 'Ed Sheeran'),
              CardRef(name: 'Khalid'),
            ],
          ),
        ).line2,
        'Ed Sheeran, Khalid',
      );
      expect(
        _lines(
          _card(
            track,
            artist: 'A',
            artists: const [CardRef(name: 'B')],
          ),
        ).line2,
        'A',
      );
      expect(_lines(_card(track)).line2, _l10n.libraryInfoUnknownArtist);
    });

    test('empty and blank strings count as missing', () {
      final card = _card(
        track,
        artist: '  ',
        artists: const [
          CardRef(name: ''),
          CardRef(name: ' Khalid '),
        ],
        subtitle: '   ',
        album: '',
      );
      final lines = _lines(card);
      expect(lines.line2, 'Khalid');
      expect(lines.line3, isNull);
      expect(
        _lines(
          _card(
            track,
            artist: '',
            artists: const [CardRef(name: ' ')],
          ),
        ).line2,
        _l10n.libraryInfoUnknownArtist,
      );
    });

    test('line 3 is the subtitle, else plays, else the album', () {
      final full = _card(track, subtitle: 'Live', plays: 5, album: 'Divide');
      expect(_lines(full, showPlays: true).line3, 'Live');
      final noSubtitle = _card(track, plays: 5, album: 'Divide');
      expect(
        _lines(noSubtitle, showPlays: true).line3,
        _l10n.onlinePlaysCount(5),
      );
      expect(_lines(noSubtitle).line3, 'Divide');
      expect(_lines(noSubtitle, showAlbum: false).line3, isNull);
      expect(
        _lines(noSubtitle, showPlays: true, showAlbum: false).line3,
        _l10n.onlinePlaysCount(5),
      );
      expect(_lines(_card(track)).line3, isNull);
    });
  });

  for (final kind in [
    OnlineCardKind.album,
    OnlineCardKind.playlist,
    OnlineCardKind.artist,
  ]) {
    final label = switch (kind) {
      OnlineCardKind.album => 'Album',
      OnlineCardKind.playlist => 'Playlist',
      _ => 'Artist',
    };
    group(kind.name, () {
      test('artist on line 2, subtitle on line 3', () {
        final lines = _lines(
          _card(kind, artist: 'The Weeknd', subtitle: '2022'),
        );
        expect(lines.line2, 'The Weeknd');
        expect(lines.line3, '2022');
      });

      test('artists[] joined on line 2 when `artist` is missing', () {
        final lines = _lines(
          _card(
            kind,
            artists: const [
              CardRef(name: 'Post Malone'),
              CardRef(name: 'Swae Lee'),
            ],
            subtitle: '2018',
          ),
        );
        expect(lines.line2, 'Post Malone, Swae Lee');
        expect(lines.line3, '2018');
      });

      test('no artist: the subtitle goes up and line 3 is empty', () {
        final lines = _lines(_card(kind, subtitle: '50 songs'));
        expect(lines.line2, '50 songs');
        expect(lines.line3, isNull);
      });

      test('neither: "<kind> · <source>" on line 2', () {
        final lines = _lines(_card(kind));
        expect(lines.line2, '$label · Audius');
        expect(lines.line3, isNull);
      });

      test('blank strings are missing; unknown source is the kind alone', () {
        final lines = _lines(
          _card(kind, artist: ' ', subtitle: ''),
          source: '',
        );
        expect(lines.line2, label);
        expect(lines.line3, isNull);
        expect(_lines(_card(kind), source: '  ').line2, label);
      });

      test('showPlays and showAlbum change nothing', () {
        final card = _card(kind, plays: 9, album: 'Divide');
        expect(
          _lines(card, showPlays: true, showAlbum: true),
          _lines(card, showPlays: false, showAlbum: false),
        );
      });
    });
  }

  group('onlineCardDetail', () {
    test('album and length, whichever exist', () {
      const track = OnlineCardKind.track;
      expect(
        onlineCardDetail(
          _card(
            track,
            album: 'Divide',
            duration: const Duration(minutes: 4, seconds: 23),
          ),
        ),
        'Divide • 4:23',
      );
      expect(onlineCardDetail(_card(track, album: 'Divide')), 'Divide');
      expect(
        onlineCardDetail(_card(track, duration: const Duration(seconds: 65))),
        '1:05',
      );
      expect(onlineCardDetail(_card(track, album: ' ')), '');
    });
  });

  group('onlineCardFooterExtent', () {
    const scaler = TextScaler.noScaling;
    final plain = KGridCard.footerExtent(scaler);
    final filled = KGridCard.footerExtent(scaler, filled: true);
    final filledDetail = KGridCard.footerExtent(
      scaler,
      filled: true,
      detail: true,
    );

    test('is the tallest kind present', () {
      OnlineCard of(OnlineCardKind k) => _card(k);
      expect(onlineCardFooterExtent(scaler, const []), plain);
      expect(
        onlineCardFooterExtent(scaler, [
          of(OnlineCardKind.playlist),
          of(OnlineCardKind.artist),
        ]),
        plain,
      );
      expect(
        onlineCardFooterExtent(scaler, [
          of(OnlineCardKind.playlist),
          of(OnlineCardKind.album),
        ]),
        filled,
      );
      expect(
        onlineCardFooterExtent(scaler, [
          of(OnlineCardKind.album),
          of(OnlineCardKind.track),
          of(OnlineCardKind.artist),
        ]),
        filledDetail,
      );
      expect(
        onlineCardFooterExtent(scaler, [of(OnlineCardKind.track)]),
        filledDetail,
      );
    });

    test('grows with the text scale', () {
      final track = [_card(OnlineCardKind.track)];
      expect(
        onlineCardFooterExtent(const TextScaler.linear(2), track),
        greaterThan(onlineCardFooterExtent(scaler, track)),
      );
    });
  });
}
