import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../domain/lyric_stanzas.dart' show lyricGapShown;
import '../../../plugins/domain/package/lyrics_spec.dart';
import '../../domain/lyrics.dart';
import '../../domain/lyrics_display_prefs.dart';
import '../../state/lyrics_settings.dart';
import '../lyric_sweep.dart';
import '../lyrics_text_styles.dart' show LyricsDimFloor;
import '../now_playing_sung_line.dart';
import '../translation/translation_placeholder.dart';
import 'chat_row.dart';
import 'lyric_rows.dart';
import 'lyrics_skin_paint.dart';
import 'lyrics_style_look.dart';

/// Finds the bubbles of the chat style (tests read them).
const Key deckBubbleKey = ValueKey('deck-bubble');
const Key deckReplyKey = ValueKey('deck-reply');

@visibleForTesting
const Key deckRuleKey = ValueKey('deck-rule');

/// Room beside and above the words in a bubble; large text takes less above.
const double _bubbleSide = 14;
const double _bubbleTop = 10;
const double _bigBubbleTop = 4;

/// Room above and below the words of a reply bubble, and the gap over it.
const double _replyPad = 5;
const double _replyGap = KSpace.x1;

const BorderRadius _bubbleRadius = BorderRadius.only(
  topLeft: Radius.circular(6),
  topRight: Radius.circular(18),
  bottomLeft: Radius.circular(18),
  bottomRight: Radius.circular(18),
);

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
  bool get deckLabelYields => true;

  // A short stretch keeps the line just sung.
  @override
  int deckLine(int index) {
    var at = index;
    if (at >= 0 && at < lines.length && lines[at].isGap && _rows[at].hidden) {
      while (at >= 0 && lines[at].isGap) {
        at--;
      }
    }
    return at;
  }

  /// One bubble and no next lines; over a long stretch, the counting bubble.
  @override
  Widget deckBody(BuildContext context, LyricsDeckCard card) {
    Widget body(BuildContext context) =>
        card.sung == null ? _stretch(context, card) : _bubble(context, card);
    if (skin == null) return body(context);
    final theme = Theme.of(context);
    return Theme(
      data: theme.copyWith(
        colorScheme: lyricsSkinBubbles(theme.colorScheme, skin),
      ),
      child: Builder(builder: body),
    );
  }

  double _deckTop(bool big) => big ? _bigBubbleTop : _bubbleTop;

  /// With no line to show: the bubble of a wordless stretch, the one before
  /// the first line too.
  Widget _stretch(BuildContext context, LyricsDeckCard card) {
    final index = card.index;
    final bubbleTop = _deckTop(card.big);
    var line = const LyricLine(Duration.zero, '');
    Duration? end;
    if (index >= 0 && index < lines.length) {
      line = lines[index];
      end = _rows[index].gapEnd;
    } else if (lines.isNotEmpty && lyricGapShown([line], [lines[0].time], 0)) {
      end = lines[0].time;
    }
    if (end == null) return SizedBox(height: card.room);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return SizedBox(
      height: card.room,
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: DecoratedBox(
          key: deckBubbleKey,
          decoration: BoxDecoration(
            color: scheme.primary,
            borderRadius: _bubbleRadius,
          ),
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: _bubbleSide,
              vertical: bubbleTop,
            ),
            child: Theme(
              data: theme.copyWith(
                colorScheme: scheme.copyWith(onSurface: scheme.onPrimary),
                extensions: [
                  ...theme.extensions.values,
                  const LyricsDimFloor(1, added: 1),
                ],
              ),
              // Large text shrinks to the card instead of wrapping out of it.
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: ChatGapContent(
                  end: end,
                  line: line,
                  phase: LyricPhase.current,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// The sung line in a bubble of its side, with its reading and translation,
  /// or the translation as a reply under it. What does not fit the room is
  /// left out, the reading first.
  Widget _bubble(BuildContext context, LyricsDeckCard card) {
    final LyricsDeckCard(
      :replies,
      :readingText,
      :position,
      :words,
      :readingWords,
      :translated,
      :pending,
      :replace,
      :rtl,
      :locale,
    ) = card;
    final original = card.original!;
    final second = _rows[card.at].second;
    final bubbleTop = _deckTop(card.big);
    const main = SungLineRow.line;
    const small = SungLineRow.deckReading;
    const extra = SungLineRow.deckTranslation;
    final scheme = Theme.of(context).colorScheme;
    final inner = card.room - 2 * bubbleTop;
    final replyHeight = _replyGap + 2 * _replyPad + extra.heightIn(context);
    // A card with no room for a second bubble keeps the translation inside.
    final fits = main.heightIn(context) + replyHeight <= inner + 1e-6;
    final reply = replies && fits ? translated : null;
    final under = reply == null && (translated != null || pending);
    final other = !replies && second;
    final ink = other ? scheme.onTertiary : scheme.onPrimary;
    final quiet = ink.withValues(alpha: .8);
    final trHeight = reply != null
        ? replyHeight
        : under
        ? extra.heightIn(context)
        : 0.0;
    final showTr = main.heightIn(context) + trHeight <= inner + 1e-6;
    var others = showTr ? trHeight : 0.0;
    final showReading =
        readingText != null &&
        main.heightIn(context) + others + small.heightIn(context) <=
            inner + 1e-6;
    if (showReading) others += small.heightIn(context);
    final mainLines = others + 2 * main.heightIn(context) <= inner + 1e-6
        ? 2
        : 1;
    Widget mainText(String text, {TextDirection? direction, Locale? locale}) =>
        main.deckText(
          context,
          text,
          color: ink,
          maxLines: mainLines,
          direction: direction,
          locale: locale,
          overflow: TextOverflow.ellipsis,
        );
    Widget swept(Widget row, List<LyricWord> words) => sweptText(
      row,
      spans: lyricSweepSpans(words),
      position: position,
      unsung: lyricUnsungOnCover,
    );
    // A swept small row is in the full ink once sung.
    Widget smallRow(String text, List<LyricWord> words) => swept(
      small.deckText(
        context,
        text,
        color: words.isEmpty ? quiet : ink,
        locale: text == original ? locale : null,
      ),
      words,
    );

    Widget shell(
      Key key,
      Color fill,
      BorderRadius radius,
      double pad,
      Widget child, {
      double side = _bubbleSide,
    }) => DecoratedBox(
      key: key,
      decoration: BoxDecoration(color: fill, borderRadius: radius),
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: side, vertical: pad),
        child: child,
      ),
    );

    return SizedBox(
      height: card.room,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: shell(
              deckBubbleKey,
              other ? scheme.tertiary : scheme.primary,
              _bubbleRadius,
              bubbleTop,
              IntrinsicWidth(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (replace && showTr)
                      smallRow(original, words)
                    else
                      swept(mainText(original, locale: locale), words),
                    if (showReading) smallRow(readingText, readingWords),
                    if (under && showTr)
                      if (translated == null)
                        SizedBox(
                          height: extra.heightIn(context),
                          width: card.width / 2,
                          child: Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: TranslationPlaceholder(
                              style: extra.styleOf(context, quiet),
                              centered: false,
                            ),
                          ),
                        )
                      else if (replace)
                        mainText(translated, direction: rtl)
                      else
                        // The rule is drawn over the row's own top: it takes no
                        // height from a card this tight.
                        DecoratedBox(
                          key: deckRuleKey,
                          decoration: BoxDecoration(
                            border: Border(
                              top: BorderSide(
                                color: ink.withValues(alpha: .35),
                              ),
                            ),
                          ),
                          child: SizedBox(
                            width: double.infinity,
                            child: extra.deckText(
                              context,
                              translated,
                              color: quiet,
                              direction: rtl,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                  ],
                ),
              ),
            ),
          ),
          if (reply != null && showTr) ...[
            const SizedBox(height: _replyGap),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: shell(
                deckReplyKey,
                scheme.tertiaryContainer,
                const BorderRadius.all(Radius.circular(14)),
                _replyPad,
                extra.deckText(
                  context,
                  reply,
                  color: scheme.onTertiaryContainer,
                  direction: rtl,
                  overflow: TextOverflow.ellipsis,
                ),
                side: KSpace.x3,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
