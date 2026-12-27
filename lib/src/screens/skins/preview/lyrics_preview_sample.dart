import '../../../lyrics/domain/lyrics.dart';

/// The made-up song of a lyrics skin preview: two stanzas, with translations.
/// A `code` skin ends about one line in three with a picture, chosen by the
/// words: the line at 18 s is one of them, so the still picture shows one.
const _lines = [
  (0, 'City lights are waking one by one', 'Đèn phố thức dậy từng ngọn một'),
  (4, 'I keep the window open wide', 'Em để cửa sổ mở thật rộng'),
  (8, 'And every car that passes through', 'Và mỗi chiếc xe lướt ngang qua'),
  (12, 'Carries a little of the night', 'Đều mang theo một chút đêm'),
  (16, '', ''),
  (18, 'Say my name before the sunrise', 'Gọi tên em trước lúc bình minh'),
  (22, 'Say it like you did before', 'Gọi như anh đã từng gọi'),
  (26, 'Every song we left unfinished', 'Mọi bài hát ta bỏ dở'),
  (30, 'Is waiting by the door', 'Vẫn đang chờ bên cửa'),
];

/// How long the made-up song runs before it starts again.
const lyricsPreviewLength = Duration(seconds: 34);

/// The line shown by a preview that stands still.
const lyricsPreviewStillLine = 6;

/// The word in the middle of a line is held, long enough to be looked at.
const _held = Duration(milliseconds: 1200);

/// The rest of its line's time is shared by the others.
const _sungFor = Duration(milliseconds: 3600);

/// [text] sung word by word from [from].
List<LyricWord> _words(Duration from, String text) {
  final found = RegExp(r'\S+').allMatches(text).toList();
  if (found.isEmpty) return const [];
  final others = found.length == 1
      ? Duration.zero
      : (_sungFor - _held) ~/ (found.length - 1);
  var at = from;
  return [
    for (var i = 0; i < found.length; i++)
      LyricWord(
        at,
        at += i == found.length ~/ 2 ? _held : others,
        found[i].start,
        found[i].end,
      ),
  ];
}

/// When a still picture is taken: just into the word in the middle of the
/// line it shows.
final lyricsPreviewStillAt = () {
  final words = lyricsPreviewSample.lines[lyricsPreviewStillLine].words;
  return words[words.length ~/ 2].start + const Duration(milliseconds: 200);
}();

final lyricsPreviewSample = Lyrics(
  lines: [
    for (final (at, text, _) in _lines)
      LyricLine(
        Duration(seconds: at),
        text,
        words: _words(Duration(seconds: at), text),
      ),
  ],
  synced: true,
  origin: LyricsOrigin.tag,
);

String lyricsPreviewTranslation(int index) => _lines[index].$3;
