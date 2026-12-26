import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/gen/app_localizations.dart';
import '../../media/domain/track_id.dart';
import '../../plugins/domain/package/lyrics_spec.dart';
import '../domain/lyrics.dart';
import '../domain/lyrics_status.dart';
import '../domain/lyrics_style.dart';
import '../domain/reading/reading_sweep.dart';
import '../domain/translation/translation_status.dart';
import '../state/playing_lyrics_providers.dart';
import '../state/resolved_lyrics_style_provider.dart';
import '../state/reading/lyrics_reading_provider.dart';
import '../state/translation/translation_layout_provider.dart';
import '../state/translation/translation_providers.dart';
import '../state/translation/translation_view.dart';
import 'lyric_sweep.dart';
import 'now_playing_lyric_state.dart';
import 'now_playing_sung_line.dart';
import 'reading/reading_text_styles.dart' show readingLangLocale;
import 'style/lyrics_skin_paint.dart';
import 'style/lyrics_style_look.dart';
import 'sung_clock.dart';
import 'translation/line_translation.dart';
import 'translation/shown_translation.dart';

const double _top = 11;
const double _side = 14;
const double _labelHeight = 13 / 11;

/// From this text scale on the card shows less.
const double _bigText = 1.6;

/// The deck's lyrics page with a tall row: the line being sung on up to two
/// lines with its reading and translation, then as many next lines, dimmed, as
/// there is room for, or what the lyrics style shows instead; or the state in
/// words with its action under it. The whole page is one tap target, so the
/// action only looks like a button. It draws to [size] and cuts nothing.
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
    final resolved = synced
        ? ref.watch(resolvedLyricsStyleProvider)
        : const ResolvedLyricsStyle(plainLyricsStyle);
    final style = resolved.style;
    final big = scaler.scale(10) >= 10 * _bigText;
    final look = lyricsStyleLook(style, const [], skin: resolved.skin);
    final labelled = look.deckLabelled && !(big && look.deckLabelYields);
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
    Widget page(double end) => Padding(
      padding: const EdgeInsets.only(left: _side).copyWith(right: end),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: _top),
          if (labelled) ...[
            // Under the frame of the style, whose ground may bring colours
            // of its own.
            Builder(
              builder: (context) => Text(
                AppLocalizations.of(context).playbackLyricsCard,
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.fade,
                style: label.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            const SizedBox(height: KSpace.x1),
          ],
          if (synced && resolved.pending)
            SizedBox(height: room)
          else if (synced)
            _Sung(
              trackId: id,
              lyrics: lyrics.lyrics,
              room: room,
              width: size.width - _side - end,
              visible: visible,
              style: style,
              skin: resolved.skin,
              big: big,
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
    if (!synced || resolved.pending) return page(_side);
    return look.deckFrame(
      trackId: id,
      lyrics: lyrics.lyrics,
      visible: visible,
      width: size.width,
      side: _side,
      scaler: scaler,
      page: page,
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
    required this.style,
    required this.skin,
    required this.big,
  });

  final LyricsSpec? skin;
  final LyricsStyle style;
  final bool big;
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

  /// The look of the style, kept for the song.
  ({Lyrics of, LyricsStyle style, LyricsSpec? skin, LyricsStyleLook look})?
  _kept;

  LyricsStyleLook _look() {
    var kept = _kept;
    if (kept == null ||
        kept.style != widget.style ||
        !identical(kept.skin, widget.skin) ||
        !identical(kept.of, widget.lyrics)) {
      kept?.look.dispose();
      kept = _kept = (
        of: widget.lyrics,
        style: widget.style,
        skin: widget.skin,
        look: lyricsStyleLook(
          widget.style,
          widget.lyrics.lines,
          skin: widget.skin,
        ),
      );
    }
    return kept.look;
  }

  @override
  void dispose() {
    _kept?.look.dispose();
    super.dispose();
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
    final look = _look();
    final at = look.deckLine(index);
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
    final bare = look.deckBare(widget.big);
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

    final replies = layout != null && !layout.replace && look.watchReplies(ref);

    return TranslationPresence(
      trackId: trackId,
      active: visible && layout != null,
      // Over the stretches too: one clock for the whole song.
      child: SungClock(
        lyrics: lyrics,
        line: sung,
        visible: visible,
        span: look.deckSpan(index),
        runsStill: look.deckClocksStill,
        builder: (context, position) {
          final words = position == null || sung == null
              ? const <LyricWord>[]
              : lyricShownWords(sung.words, sung.text, original!);
          final body = LyricsDeckCard(
            trackId: trackId,
            lines: lines,
            index: index,
            at: at,
            sung: sung,
            room: room,
            width: width,
            visible: visible,
            big: widget.big,
            bare: bare,
            replies: replies,
            original: original,
            readingText: readingText,
            translated: translated,
            pending: pending,
            replace: replace,
            rtl: rtl,
            locale: locale,
            position: position,
            words: words,
            readingWords: readingText == null
                ? const []
                : readingSweep(words, lineReading!.segments),
          );
          return lyricsSkinFace(
            widget.skin,
            Builder(builder: (context) => look.deckBody(context, body)),
          );
        },
      ),
    );
  }
}
