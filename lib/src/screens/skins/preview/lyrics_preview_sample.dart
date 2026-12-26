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

final lyricsPreviewSample = Lyrics(
  lines: [
    for (final (at, text, _) in _lines) LyricLine(Duration(seconds: at), text),
  ],
  synced: true,
  origin: LyricsOrigin.tag,
);

String lyricsPreviewTranslation(int index) => _lines[index].$3;
