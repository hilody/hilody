import 'dart:convert';

import 'package:crypto/crypto.dart';

// Replies may omit optional tags even on getSong. A browse result needs
// enough metadata to distinguish a complete song from a compact listing.
const _fields = [
  'title',
  'album',
  'albumId',
  'artist',
  'artists',
  'albumArtist',
  'albumArtists',
  'track',
  'discNumber',
  'year',
  'genre',
  'genres',
  'duration',
  'size',
  'suffix',
  'bitRate',
  'coverArt',
  'musicBrainzId',
  'replayGain',
  'contributors',
  'displayComposer',
];

Object? _canonical(Object? value) => switch (value) {
  Map<String, dynamic> m => {
    for (final key in m.keys.toList()..sort()) key: _canonical(m[key]),
  },
  List values => values.map(_canonical).toList(),
  _ => value,
};

String? subsonicFingerprint(Map<String, dynamic> song, {bool detail = false}) {
  if (!detail &&
      (!const [
            'title',
            'album',
            'albumId',
            'duration',
            'size',
            'suffix',
            'bitRate',
            'musicBrainzId',
            'replayGain',
            'albumArtists',
            'genres',
          ].every(song.containsKey) ||
          !song.containsKey('artists'))) {
    return null;
  }
  return sha1
      .convert(
        utf8.encode(
          jsonEncode([for (final field in _fields) _canonical(song[field])]),
        ),
      )
      .toString();
}
