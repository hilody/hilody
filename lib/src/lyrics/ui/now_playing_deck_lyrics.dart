import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/gen/app_localizations.dart';
import '../../media/domain/track_id.dart';
import '../domain/lyrics.dart';
import '../domain/lyrics_status.dart';
import '../domain/reading/reading_sweep.dart';
import '../domain/translation/translation_status.dart';
import '../state/playing_lyrics_providers.dart';
import '../state/reading/lyrics_reading_provider.dart';
import '../state/translation/translation_layout_provider.dart';
import '../state/translation/translation_providers.dart';
import '../state/translation/translation_view.dart';
import 'lyric_sweep.dart';
import 'lyrics_gap_mark.dart';
import 'now_playing_lyric_state.dart';
import 'now_playing_sung_line.dart';
import 'reading/reading_text_styles.dart' show readingLangLocale;
import 'sung_clock.dart';
import 'translation/line_translation.dart';
import 'translation/shown_translation.dart';
import 'translation/translation_placeholder.dart';

const double _top = 11;
const double _side = 14;
const double _labelHeight = 13 / 11;

/// The deck's lyrics page with a tall row: the line being sung on up to two
/// lines with its reading and translation, then as many next lines, dimmed, as
/// there is room for; or the state in words with its action under it. The whole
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
    final room =
        size.height -
        _top -
        // A line is laid out on whole pixels.
        (scaler.scale(label.fontSize!) * _labelHeight - 1e-6).ceilToDouble() -
        KSpace.x1;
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
          Text(
            AppLocalizations.of(context).playbackLyricsCard,
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.fade,
            style: label,
          ),
          const SizedBox(height: KSpace.x1),
          if (lyrics is LyricsShown && lyrics.lyrics.synced && id != null)
            _Sung(
              trackId: id,
              lyrics: lyrics.lyrics,
              room: room,
              width: size.width - 2 * _side,
              visible: visible,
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
  });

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

    final sung = line == null || line.isGap ? null : line;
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
    final lineReading = sung == null ? null : reading?.readingFor(sung);
    final original = sung == null
        ? null
        : lineReading?.shownText(sung.text) ?? sung.text;
    final readingText = lineReading != null && lineReading.hasText
        ? lineReading.text
        : null;
    final translated = shown.text;
    final replace = translated != null && layout!.replace;
    final rtl = layout != null && layout.rtl ? TextDirection.rtl : null;

    const main = SungLineRow.line;
    const small = SungLineRow.deckReading;
    const extra = SungLineRow.deckTranslation;
    final others =
        (readingText == null ? 0.0 : small.heightIn(context)) +
        (translated == null && !shown.pending ? 0.0 : extra.heightIn(context));
    final mainLines = others + 2 * main.heightIn(context) <= room ? 2 : 1;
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
    final next = lines
        .skip(index + 1)
        .where((l) => !l.isGap)
        .take(math.max(0, left ~/ SungLineRow.deckNext.heightIn(context)))
        .toList();

    return TranslationPresence(
      trackId: trackId,
      active: visible && layout != null,
      child: SungClock(
        lyrics: lyrics,
        line: sung,
        visible: visible,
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
              else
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
              else if (shown.pending)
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
}
