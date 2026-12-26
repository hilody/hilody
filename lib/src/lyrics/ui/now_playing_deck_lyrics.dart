import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/gen/app_localizations.dart';
import '../../foundation/format/duration_clock.dart';
import '../../media/domain/track_id.dart';
import '../domain/lyric_stanzas.dart' show lyricGapShown, lyricLineEnds;
import '../domain/lyrics.dart';
import '../domain/lyrics_status.dart';
import '../domain/lyrics_style.dart';
import '../domain/reading/reading_sweep.dart';
import '../domain/translation/translation_status.dart';
import '../state/lyrics_settings.dart';
import '../state/playing_lyrics_providers.dart';
import '../state/reading/lyrics_reading_provider.dart';
import '../state/translation/translation_layout_provider.dart';
import '../state/translation/translation_providers.dart';
import '../state/translation/translation_view.dart';
import 'lyric_sweep.dart';
import 'lyrics_gap_mark.dart';
import 'lyrics_text_styles.dart' show LyricsDimFloor;
import 'now_playing_lyric_state.dart';
import 'now_playing_sung_line.dart';
import 'reading/reading_text_styles.dart' show readingLangLocale;
import 'style/chat_layout.dart';
import 'style/chat_row.dart' show ChatGapContent, LyricPhase;
import 'style/route_train.dart' show RouteLegPainter;
import 'sung_clock.dart';
import 'translation/line_translation.dart';
import 'translation/shown_translation.dart';
import 'translation/translation_placeholder.dart';

const double _top = 11;
const double _side = 14;
const double _labelHeight = 13 / 11;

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

/// Room of the route style's leg of track.
const double _legHeight = 28;

/// Finds the leg of the route style (tests read its painter).
const Key deckLegKey = ValueKey('deck-leg');

const BorderRadius _bubbleRadius = BorderRadius.only(
  topLeft: Radius.circular(6),
  topRight: Radius.circular(18),
  bottomLeft: Radius.circular(18),
  bottomRight: Radius.circular(18),
);

/// From this text scale on, the chat bubble takes the label's room.
const double _bigText = 1.6;

/// The deck's lyrics page with a tall row: the line being sung on up to two
/// lines with its reading and translation, then as many next lines, dimmed, as
/// there is room for (in the chat style, one bubble with the sung line and no
/// next lines, and a bubble of its own for a long wordless stretch); or the state in words with its action under it. The whole
/// page is one tap target, so the action only looks like a button. It draws to
/// [size] and cuts nothing.
class DeckLyrics extends ConsumerWidget {
  const DeckLyrics({
    super.key,
    required this.playing,
    required this.state,
    required this.size,
    required this.visible,
  });

  final PlayingLyrics playing;
  final NowPlayingLyricState state;
  final Size size;

  /// Whether this page of the deck is the one shown: only then is a
  /// translation asked for.
  final bool visible;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scaler = MediaQuery.textScalerOf(context);
    final label = theme.textTheme.labelSmall!.copyWith(
      height: _labelHeight,
      color: theme.colorScheme.onSurfaceVariant,
    );
    final lyrics = playing.lyrics;
    final id = playing.trackId;
    final synced = lyrics is LyricsShown && lyrics.lyrics.synced && id != null;
    final style = synced ? ref.watch(lyricsStyleProvider) : LyricsStyle.list;
    final chat = style == LyricsStyle.chat;
    final route = style == LyricsStyle.route;
    final big = scaler.scale(10) >= 10 * _bigText;
    final labelled = !((chat || route) && big);
    final room =
        size.height -
        _top -
        // A line is laid out on whole pixels.
        (labelled
            ? (scaler.scale(label.fontSize!) * _labelHeight - 1e-6)
                      .ceilToDouble() +
                  KSpace.x1
            : 0);
    final actionStyle = theme.textTheme.labelLarge!.copyWith(
      fontWeight: FontWeight.w700,
    );
    var left = room;
    if (state.action != null) {
      final line = scaler.scale(actionStyle.fontSize!) * actionStyle.height!;
      left -= (line - 1e-6).ceilToDouble() + 2 * KSpace.x1 + KSpace.x2;
    }
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: _side),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: _top),
          if (labelled) ...[
            Text(
              AppLocalizations.of(context).playbackLyricsCard,
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.fade,
              style: label,
            ),
            const SizedBox(height: KSpace.x1),
          ],
          if (synced)
            _Sung(
              trackId: id,
              lyrics: lyrics.lyrics,
              room: room,
              width: size.width - 2 * _side,
              visible: visible,
              chat: chat,
              route: route,
              big: big,
              bubbleTop: big ? _bigBubbleTop : _bubbleTop,
            )
          else if (state.text.isNotEmpty)
            // The action is laid out first; the sentence takes what is left.
            SizedBox(
              height: room,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Flexible(
                    child: SungLineRow.line.deckText(
                      context,
                      state.text,
                      color: theme.colorScheme.onSurface,
                      maxLines:
                          left + 0.001 >= 2 * SungLineRow.line.heightIn(context)
                          ? 2
                          : 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (state.action case final action?) ...[
                    const SizedBox(height: KSpace.x2),
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: theme.colorScheme.primary.withValues(
                            alpha: 0.18,
                          ),
                          borderRadius: KRadius.sm,
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: KSpace.x3,
                            vertical: KSpace.x1,
                          ),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(action, style: actionStyle),
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// The synced part; it watches the line index itself.
class _Sung extends ConsumerStatefulWidget {
  const _Sung({
    required this.trackId,
    required this.lyrics,
    required this.room,
    required this.width,
    required this.visible,
    required this.chat,
    required this.route,
    required this.big,
    required this.bubbleTop,
  });

  final bool chat;
  final bool route;
  final bool big;
  final double bubbleTop;
  final TrackId trackId;
  final Lyrics lyrics;
  final double room;
  final double width;
  final bool visible;

  @override
  ConsumerState<_Sung> createState() => _SungState();
}

class _SungState extends ConsumerState<_Sung> {
  /// The translation last seen on the shown page: the request is let go while
  /// another page shows, and a new one starts with nothing.
  ({TrackId id, TranslationView view})? _held;

  /// What the chat style knows about each line.
  ({Lyrics of, List<ChatLine> rows})? _chat;

  List<ChatLine> _chatLines() {
    var chat = _chat;
    if (chat == null || !identical(chat.of, widget.lyrics)) {
      chat = _chat = (of: widget.lyrics, rows: chatLines(widget.lyrics.lines));
    }
    return chat.rows;
  }

  @override
  Widget build(BuildContext context) {
    final _Sung(:trackId, :lyrics, :room, :width, :visible) = widget;
    final index = ref.watch(playingLyricsLineProvider);
    final layout = ref.watch(translationLayoutProvider(trackId));
    final reading = ref
        .watch(lyricsReadingProvider((trackId: trackId, lyrics: lyrics)))
        .asData
        ?.value;
    final locale = readingLangLocale(
      ref.watch(lyricsDetectedLangProvider((trackId: trackId, lyrics: lyrics))),
    );
    final lines = lyrics.lines;
    final line = index < 0 || index >= lines.length ? null : lines[index];
    final scheme = Theme.of(context).colorScheme;
    final quiet = scheme.onSurfaceVariant;

    var at = index;
    if (widget.chat && line != null && line.isGap && _chatLines()[at].hidden) {
      // A short stretch keeps the line just sung.
      while (at >= 0 && lines[at].isGap) {
        at--;
      }
    }
    final sung = at < 0 || at >= lines.length || lines[at].isGap
        ? null
        : lines[at];
    final live = visible && layout != null
        ? ref.watch(trackTranslationProvider(trackId))
        : null;
    final asked = live != null && live.status is! StatusIdle;
    if (asked) _held = (id: trackId, view: live);
    final view = asked
        ? live
        : _held?.id == trackId
        ? _held!.view
        : null;
    final of = sung == null || layout == null || view == null
        ? (text: null, pending: false)
        : lineTranslationOf(sung, view);
    // No bar pulses on a page nobody sees.
    final shown = (text: of.text, pending: visible && of.pending);
    // The route style with large text shows the line and the leg only.
    final bare = widget.route && widget.big;
    final lineReading = sung == null ? null : reading?.readingFor(sung);
    final original = sung == null
        ? null
        : lineReading?.shownText(sung.text) ?? sung.text;
    final readingText = !bare && lineReading != null && lineReading.hasText
        ? lineReading.text
        : null;
    final replace = shown.text != null && layout!.replace;
    final translated = bare && !replace ? null : shown.text;
    final pending = !bare && shown.pending;
    final rtl = layout != null && layout.rtl ? TextDirection.rtl : null;

    const main = SungLineRow.line;
    const small = SungLineRow.deckReading;
    const extra = SungLineRow.deckTranslation;
    if (widget.chat) {
      final replies =
          layout != null &&
          !layout.replace &&
          ref.watch(lyricsChatReplyProvider);
      return TranslationPresence(
        trackId: trackId,
        active: visible && layout != null,
        // Over the stretches too: one clock for the whole song.
        child: SungClock(
          lyrics: lyrics,
          line: sung,
          visible: visible,
          builder: (context, position) {
            if (sung == null) return _stretch(context, index);
            final words = position == null
                ? const <LyricWord>[]
                : lyricShownWords(sung.words, sung.text, original!);
            return _bubble(
              context,
              second: _chatLines()[at].second,
              replies: replies,
              original: original!,
              readingText: readingText,
              position: position,
              words: words,
              readingWords: readingText == null
                  ? const []
                  : readingSweep(words, lineReading!.segments),
              translated: translated,
              pending: pending,
              replace: replace,
              rtl: rtl,
              locale: locale,
            );
          },
        ),
      );
    }
    final others =
        (readingText == null ? 0.0 : small.heightIn(context)) +
        (translated == null && !pending ? 0.0 : extra.heightIn(context));

    // The route style: the leg takes its room first, then the next line when
    // there is some left; large text shows no next line.
    // The last station has no leg to run, as in the list.
    final end = widget.route && line != null && !_chatLines()[index].last
        ? lyricLineEnds(lines)[index]
        : null;
    final after = lines.skip(index + 1).where((l) => !l.isGap).firstOrNull;
    final nextHeight = SungLineRow.deckNext.heightIn(context);
    final used = main.heightIn(context) + others;
    final leg = widget.route && used + _legHeight <= room + 1e-6;
    final nextRow =
        leg &&
        !widget.big &&
        after != null &&
        used + _legHeight + nextHeight <= room + 1e-6;
    final free = room - (leg ? _legHeight : 0) - (nextRow ? nextHeight : 0);
    final mainLines = others + 2 * main.heightIn(context) <= free ? 2 : 1;
    final drawn = replace ? translated : original;

    // The next lines go by what the sung one really takes.
    final taken = drawn == null
        ? 1
        : main.linesIn(
            context,
            drawn,
            width: width,
            maxLines: mainLines,
            locale: replace ? null : locale,
          );
    final left =
        room - others - taken * main.heightIn(context) - KSpace.x1 + 1e-6;
    final next = widget.route
        ? const <LyricLine>[]
        : lines
              .skip(index + 1)
              .where((l) => !l.isGap)
              .take(math.max(0, left ~/ nextHeight))
              .toList();

    return TranslationPresence(
      trackId: trackId,
      active: visible && layout != null,
      child: SungClock(
        lyrics: lyrics,
        line: sung,
        visible: visible,
        span: end == null ? null : (from: line!.time, to: end),
        builder: (context, position) {
          final words = position == null || sung == null
              ? const <LyricWord>[]
              : lyricShownWords(sung.words, sung.text, original!);
          final readingWords = readingText == null
              ? const <LyricWord>[]
              : readingSweep(words, lineReading!.segments);
          Widget swept(
            Widget row,
            List<LyricWord> words, [
            double unsung = lyricUnsung,
          ]) => sweptText(
            row,
            spans: lyricSweepSpans(words),
            position: position,
            unsung: unsung,
          );
          // Around the sweep, which needs the text right under it.
          Widget mainText(
            String text,
            List<LyricWord> words, {
            TextDirection? direction,
            Locale? locale,
          }) => KGroundAccent(
            builder: (context, accent) => swept(
              main.deckText(
                context,
                text,
                color: accent,
                maxLines: mainLines,
                direction: direction,
                locale: locale,
              ),
              words,
              lyricUnsungOnCover,
            ),
          );

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (original == null)
                SizedBox(
                  height: main.heightIn(context),
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: KGroundAccent(
                      builder: (context, accent) => LyricsGapMark(
                        active: visible && line != null,
                        color: accent,
                      ),
                    ),
                  ),
                )
              else if (!replace)
                mainText(original, words, locale: locale)
              else if (!bare)
                swept(
                  small.deckText(
                    context,
                    original,
                    color: words.isEmpty ? quiet : scheme.onSurface,
                    locale: locale,
                  ),
                  words,
                ),
              if (readingText != null)
                swept(
                  small.deckText(
                    context,
                    readingText,
                    color: readingWords.isEmpty ? quiet : scheme.onSurface,
                  ),
                  readingWords,
                ),
              if (translated != null)
                replace
                    ? mainText(translated, const [], direction: rtl)
                    : extra.deckText(
                        context,
                        translated,
                        color: scheme.onSurface,
                        direction: rtl,
                      )
              else if (pending)
                SizedBox(
                  height: extra.heightIn(context),
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TranslationPlaceholder(
                      style: extra.styleOf(context, quiet),
                      centered: false,
                    ),
                  ),
                ),
              if (leg)
                RepaintBoundary(
                  child: ExcludeSemantics(
                    child: CustomPaint(
                      key: deckLegKey,
                      size: const Size(double.infinity, _legHeight),
                      painter: RouteLegPainter(
                        line: line,
                        end: end,
                        position: position,
                        scheme: scheme,
                      ),
                    ),
                  ),
                ),
              if (nextRow)
                Row(
                  spacing: KSpace.x4,
                  children: [
                    ExcludeSemantics(
                      child: SungLineRow.deckNext.deckText(
                        context,
                        formatClock(after.time),
                        color: quiet,
                      ),
                    ),
                    Expanded(
                      child: Align(
                        alignment: AlignmentDirectional.centerEnd,
                        child: SungLineRow.deckNext.deckText(
                          context,
                          after.text,
                          color: quiet,
                          locale: locale,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  ],
                ),
              if (next.isNotEmpty) const SizedBox(height: KSpace.x1),
              for (final l in next)
                SungLineRow.deckNext.deckText(
                  context,
                  l.text,
                  color: scheme.onSurface.withValues(alpha: 0.4),
                  locale: locale,
                ),
            ],
          );
        },
      ),
    );
  }

  /// The chat style with no line to show: the bubble of a wordless stretch,
  /// the one before the first line too.
  Widget _stretch(BuildContext context, int index) {
    final lines = widget.lyrics.lines;
    var line = const LyricLine(Duration.zero, '');
    Duration? end;
    if (index >= 0 && index < lines.length) {
      line = lines[index];
      end = _chatLines()[index].gapEnd;
    } else if (lines.isNotEmpty && lyricGapShown([line], [lines[0].time], 0)) {
      end = lines[0].time;
    }
    if (end == null) return SizedBox(height: widget.room);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return SizedBox(
      height: widget.room,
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
              vertical: widget.bubbleTop,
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

  /// The chat style: the sung line in a bubble of its side, with its reading
  /// and translation, or the translation as a reply under it. What does not
  /// fit the room is left out, the reading first.
  Widget _bubble(
    BuildContext context, {
    required bool second,
    required bool replies,
    required String original,
    required String? readingText,
    required ValueListenable<Duration>? position,
    required List<LyricWord> words,
    required List<LyricWord> readingWords,
    required String? translated,
    required bool pending,
    required bool replace,
    required TextDirection? rtl,
    required Locale? locale,
  }) {
    const main = SungLineRow.line;
    const small = SungLineRow.deckReading;
    const extra = SungLineRow.deckTranslation;
    final scheme = Theme.of(context).colorScheme;
    final inner = widget.room - 2 * widget.bubbleTop;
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
      height: widget.room,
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
              widget.bubbleTop,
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
                          width: widget.width / 2,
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
