import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../plugins/domain/package/lyrics_spec.dart';
import '../../domain/lyrics.dart';
import '../../domain/lyrics_display_prefs.dart';
import '../../state/lyrics_settings.dart';
import '../lyric_sweep.dart';
import 'chat_row.dart';
import 'lyric_rows.dart';
import 'lyrics_skin_paint.dart';
import 'lyrics_style_look.dart';

/// Size of the words in a chat bubble, against the line size.
const double _bubbleScale = 0.8;

/// The foot of the sung bubble stands this far down, and the list starts this
/// close to the top.
const double _anchor = 0.72;

/// The same with a reply bubble under every translated line.
const double _replyAnchor = 0.84;

/// The two-sided chat: a bubble per line.
class ChatLyricsLook extends LyricsStyleLook {
  ChatLyricsLook(this.lines, {this.skin});

  final List<LyricLine> lines;
  final LyricsSpec? skin;
  late final List<LyricRow> _rows = lyricRows(lines);

  @override
  double anchor({required bool replies}) => replies ? _replyAnchor : _anchor;

  @override
  bool get anchorsFoot => true;

  @override
  double get topRoom => KSpace.x3;

  @override
  bool get shapedByAlign => true;

  @override
  bool get showsCover => true;

  @override
  bool get answers => true;

  @override
  bool watchReplies(WidgetRef ref) => ref.watch(lyricsChatReplyProvider);

  @override
  double sidePadding(KLyricsMetrics metrics) => metrics.chatSidePadding;

  @override
  double listPadding(double side, {required bool centered}) => side;

  @override
  double get wordScale => _bubbleScale;

  @override
  bool get hugsWords => true;

  // In a bubble the dim floor alone says how faint a line that is not sung is,
  // so every setting starts from the faintest the floor raises.
  @override
  LyricsDim wordsDim(LyricsDim set) => LyricsDim.light;

  // A bubble is a ground of its own, whatever the place.
  @override
  double unsung(double place) => lyricUnsungOnCover;

  @override
  bool get marksPast => true;

  @override
  Widget row(BuildContext context, LyricsRowParts parts) => ChatRow(
    deck: parts.deck == null
        ? null
        : (low: parts.deck!.low, rtl: parts.deck!.rtl),
    data: _rows[parts.index],
    style: ChatStyle(
      art: parts.art,
      bubbleMax: parts.bubbleMax,
      replies: parts.replies,
      skin: skin,
    ),
    line: parts.line,
    phase: parts.phase,
    dim: parts.dim,
    align: parts.align,
    duration: parts.duration,
    onTap: parts.onTap,
    words: parts.words,
    reply: parts.reply,
  );

  @override
  double rowExtra(TextScaler scaler, {required bool centered}) =>
      KSpace.x1 + super.rowExtra(scaler, centered: centered);

  // The rule above the translation, or a reply's own padding and the wider
  // space between lines.
  @override
  double translationExtra({required bool replies}) => replies ? 28 : 12;

  @override
  double extent(int? index, double line, TextScaler scaler) {
    // Any other answer here is taken as the height of every row, and none is
    // asked for on its own.
    if (index == null) return 0;
    // What a row has of its own, or nothing for a hidden one.
    final row = _rows[index];
    if (row.hidden) return 0;
    final note = scaler.scale(12) * 1.33;
    final opens = row.first || lines[index].isGap;
    return line +
        (index > 0 && opens ? 14 - KSpace.x1 : 0) +
        (row.header ? note + 10 : 0) +
        (row.again != null ? note + 3 : 0);
  }

  @override
  bool get scrollsOnDeck => true;

  // The padding of the bubble, above and under its words.
  @override
  double wordsRoom(bool low) => low ? 14 : 20;

  @override
  double deckTail(bool low) => low ? 7 : 10;

  @override
  double get deckTranslationSize => 15;
}
