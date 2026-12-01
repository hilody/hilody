import 'read_notes.dart';
import 'script_call.dart';

class OnlineGenre {
  const OnlineGenre({
    required this.title,
    this.group,
    this.color,
    required this.call,
  });

  final String title;
  final String? group;

  /// 0xRRGGBB, or null.
  final int? color;

  /// Script `genre` with the entry's input.
  final ScriptCall call;
}

class GenreGroup {
  const GenreGroup({this.title, required this.genres});

  final String? title;
  final List<OnlineGenre> genres;
}

class GenreList {
  const GenreList(this.groups);

  final List<GenreGroup> groups;
}

class GenreListRead {
  const GenreListRead(this.list, [this.notes = const [], this.dropped = 0]);

  final GenreList list;
  final List<String> notes;
  final int dropped;

  String? get rejectionSummary => dropSummary(notes, dropped);
}
