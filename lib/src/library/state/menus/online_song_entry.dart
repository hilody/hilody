import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;

import '../../../media/domain/remote_track_info.dart';
import '../../../media/domain/track_id.dart';

/// One online song as the port is asked about it: the facts the library
/// already read ([remote] with the stored web link, the artist text, the
/// album name) plus the song's id, under which the ids of its artists and
/// album are looked up. Compared by value: it is a provider family key.
class OnlineSongKey {
  const OnlineSongKey({
    required this.id,
    required this.remote,
    this.artistText,
    this.albumName,
  });

  final TrackId id;
  final RemoteTrackInfo remote;

  /// `tracks.artist`: every artist name in one text.
  final String? artistText;

  /// `tracks.album`.
  final String? albumName;

  @override
  bool operator ==(Object other) =>
      other is OnlineSongKey &&
      other.id == id &&
      other.remote == remote &&
      other.artistText == artistText &&
      other.albumName == albumName;

  @override
  int get hashCode => Object.hash(id, remote, artistText, albumName);

  @override
  String toString() => 'OnlineSongKey($id)';
}

/// An online page a name can open: the router [location] and the [name] the
/// opened page gets (as the route's `extra`), so a page that cannot load can
/// still say what it was asked for.
class OnlinePlace {
  const OnlinePlace({required this.location, required this.name});

  final String location;
  final String name;

  @override
  bool operator ==(Object other) =>
      other is OnlinePlace && other.location == location && other.name == name;

  @override
  int get hashCode => Object.hash(location, name);

  @override
  String toString() => 'OnlinePlace()';
}

/// A stretch of the artist text: the [text] as stored, linked to [place]
/// where it is the whole name of an artist the plugin's page exists for.
class OnlineTextPiece {
  const OnlineTextPiece(this.text, {this.place});

  final String text;
  final OnlinePlace? place;

  @override
  bool operator ==(Object other) =>
      other is OnlineTextPiece && other.text == text && other.place == place;

  @override
  int get hashCode => Object.hash(text, place);

  @override
  String toString() => 'OnlineTextPiece()';
}

/// The stored album name, linked to [place] when its page can be opened.
class OnlineAlbum {
  const OnlineAlbum(this.name, {this.place});

  final String name;
  final OnlinePlace? place;

  @override
  bool operator ==(Object other) =>
      other is OnlineAlbum && other.name == name && other.place == place;

  @override
  int get hashCode => Object.hash(name, place);

  @override
  String toString() => 'OnlineAlbum()';
}

/// What a screen may show about the artists, album and web page of one online
/// song, right now. Facts only: no strings, no widgets. Immutable, compared by
/// value, so a watcher is told only when a fact changed.
class OnlineSongLinks {
  const OnlineSongLinks({this.artists = const [], this.album, this.webLink});

  /// The pieces of the artist text in order; joined, their text is the stored
  /// text. Empty when the song has none.
  final List<OnlineTextPiece> artists;

  /// Null when the song has no album name.
  final OnlineAlbum? album;

  /// The song's page on the web, only when it may be shown and copied; the
  /// link of a removed plugin is judged by its own host.
  final String? webLink;

  /// Nothing linked: the stored texts as plain pieces.
  factory OnlineSongLinks.plain(OnlineSongKey song) => OnlineSongLinks(
    artists: [
      if (song.artistText != null && song.artistText!.isNotEmpty)
        OnlineTextPiece(song.artistText!),
    ],
    album: song.albumName == null || song.albumName!.isEmpty
        ? null
        : OnlineAlbum(song.albumName!),
  );

  @override
  bool operator ==(Object other) =>
      other is OnlineSongLinks &&
      other.album == album &&
      other.webLink == webLink &&
      const ListEquality<OnlineTextPiece>().equals(other.artists, artists);

  @override
  int get hashCode => Object.hash(album, webLink, Object.hashAll(artists));

  @override
  String toString() => 'OnlineSongLinks()';
}

/// The online half of a song's facts. `library` cannot import `online`, so it
/// owns this interface and the app (above both) supplies the implementation
/// through [onlineSongEntryProvider].
abstract interface class OnlineSongEntry {
  /// The facts of [song] as something to watch. Never a one-time read: the
  /// plugin can be removed, locked, updated or reinstalled and the ids can
  /// change in the database while a page is open. Runs no plugin and makes no
  /// request. A failed read gives the plain facts, never an error.
  ProviderListenable<OnlineSongLinks> linksOf(OnlineSongKey song);

  /// The facts of [song] as they are now, once every input has been read
  /// (the stored ids and the link rule come from the database): for a menu
  /// built once. The same rule as [linksOf]. Runs no plugin and makes no
  /// request. Throws when an input cannot be read: the caller leaves the
  /// linked rows out.
  Future<OnlineSongLinks> readLinks(
    ProviderContainer container,
    OnlineSongKey song,
  );
}

/// The online entry of the library; null (every text plain, no web link) until
/// the app overrides it.
final onlineSongEntryProvider = Provider<OnlineSongEntry?>((_) => null);

/// The facts of [OnlineSongKey] through the port, kept alive while watched.
/// Plain when the app provided none. A page or a menu watches this, never
/// reads it once.
final onlineSongLinksProvider = Provider.autoDispose
    .family<OnlineSongLinks, OnlineSongKey>((ref, song) {
      final entry = ref.watch(onlineSongEntryProvider);
      if (entry == null) return OnlineSongLinks.plain(song);
      return ref.watch(entry.linksOf(song));
    });
