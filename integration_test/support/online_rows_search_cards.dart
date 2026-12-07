import 'package:kanaru/src/online/domain/contract/online_card.dart';

/// Cards of the search self-check, each hitting one line rule of the online
/// tables of `mockups/screens/00-row-lines.md`. Shown as rows, as a grid and
/// as top results.
const searchCards = <OnlineCard>[
  // A track with an `artist`, an album and a length.
  OnlineCard(
    kind: OnlineCardKind.track,
    id: 'q-1',
    title: 'Blinding Lights',
    artist: 'The Weeknd',
    album: CardRef(name: 'After Hours'),
    duration: Duration(minutes: 3, seconds: 20),
  ),
  // A track whose plugin gave only the `artists` array.
  OnlineCard(
    kind: OnlineCardKind.track,
    id: 'q-2',
    title: 'Perfect Duet',
    artists: [
      CardRef(name: 'Ed Sheeran'),
      CardRef(name: 'Beyoncé'),
    ],
    album: CardRef(name: 'Divide'),
    duration: Duration(minutes: 4, seconds: 19),
  ),
  // A track with no artist at all.
  OnlineCard(
    kind: OnlineCardKind.track,
    id: 'q-3',
    title: 'Levitating',
    duration: Duration(minutes: 3, seconds: 23),
  ),
  // A playlist with a subtitle and no owner: the subtitle goes to line 2.
  OnlineCard(
    kind: OnlineCardKind.playlist,
    id: 'q-4',
    title: 'Today’s Top Hits',
    subtitle: '50 bài',
  ),
  // A playlist with neither: "Playlist · <source>".
  OnlineCard(kind: OnlineCardKind.playlist, id: 'q-5', title: 'Chill Hits'),
  // A playlist with an owner and a subtitle: the subtitle is line 3.
  OnlineCard(
    kind: OnlineCardKind.playlist,
    id: 'q-6',
    title: 'RapCaviar',
    artist: 'Spotify',
    subtitle: '50 bài',
  ),
  OnlineCard(
    kind: OnlineCardKind.album,
    id: 'q-7',
    title: 'Midnights',
    artist: 'Taylor Swift',
  ),
  OnlineCard(kind: OnlineCardKind.artist, id: 'q-8', title: 'Dua Lipa'),
];

/// Top results: a song and an album, then a playlist and an artist.
const topSongAndAlbum = <OnlineCard>[
  OnlineCard(
    kind: OnlineCardKind.track,
    id: 't-1',
    title: 'Perfect Duet',
    artists: [
      CardRef(name: 'Ed Sheeran'),
      CardRef(name: 'Beyoncé'),
    ],
    album: CardRef(name: 'Divide'),
    duration: Duration(minutes: 4, seconds: 19),
    webUrl: 'https://audius.example/t-1',
  ),
  OnlineCard(
    kind: OnlineCardKind.track,
    id: 't-2',
    title: 'Levitating',
    duration: Duration(minutes: 3, seconds: 23),
    webUrl: 'https://audius.example/t-2',
  ),
  OnlineCard(
    kind: OnlineCardKind.album,
    id: 't-3',
    title: 'Divide',
    artist: 'Ed Sheeran',
    subtitle: 'Deluxe',
    webUrl: 'https://audius.example/t-3',
  ),
];

const topPlaylistAndArtist = <OnlineCard>[
  OnlineCard(
    kind: OnlineCardKind.playlist,
    id: 't-4',
    title: 'Chill Hits',
    webUrl: 'https://audius.example/t-4',
  ),
  OnlineCard(
    kind: OnlineCardKind.playlist,
    id: 't-5',
    title: 'RapCaviar',
    artist: 'Spotify',
    subtitle: '50 bài',
    webUrl: 'https://audius.example/t-5',
  ),
  OnlineCard(
    kind: OnlineCardKind.artist,
    id: 't-6',
    title: 'Harry Styles',
    subtitle: '9 Tr nghe',
    webUrl: 'https://audius.example/t-6',
  ),
];
