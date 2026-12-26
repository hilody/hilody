import 'online/lyrics_artist_names.dart';

final _bracketed = RegExp(r'\s*[(\[].*$');

/// The name a line is put under when the lyrics do not say who sings it: the
/// only artist of the song, else its title, never a guess among several.
/// [artists] are the library's; empty reads them from the [artist] tag.
String lyricSpeaker({
  required String title,
  String? artist,
  List<String> artists = const [],
}) {
  final names = artists.isNotEmpty ? artists : matchArtistNames(artist ?? '');
  if (names.length == 1) return names.single;
  final bare = title.replaceFirst(_bracketed, '');
  return bare.isEmpty ? title : bare;
}
