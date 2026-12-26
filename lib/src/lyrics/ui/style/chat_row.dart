import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../foundation/format/duration_clock.dart';
import '../../../media/domain/cover_files.dart';
import '../../../media/domain/track_art.dart';
import '../../../playback/state/playback_position_provider.dart';
import '../../../playback/ui/track_cover.dart';
import '../../../plugins/domain/package/lyrics_spec.dart';
import '../../../plugins/domain/package/seekbar_spec.dart';
import '../../domain/lyrics.dart';
import '../../domain/lyrics_display_prefs.dart';
import '../lyrics_text_styles.dart';
import 'code_font.dart' show lyricsFace;
import 'lyric_rows.dart';
import 'lyrics_skin_paint.dart';

/// Finds the bubble of a row (tests read its decoration).
const Key chatBubbleKey = ValueKey('chat-bubble');
const Key chatAvatarKey = ValueKey('chat-avatar');
const Key chatReplyKey = ValueKey('chat-reply');

/// What the rows of one chat view share.
class ChatStyle {
  const ChatStyle({
    required this.art,
    required this.bubbleMax,
    this.replies = false,
    this.skin,
  });

  /// The skin whose colours the bubbles take.
  final LyricsSpec? skin;

  /// Cover of the playing song, cut into the two pictures.
  final TrackArt art;

  /// Widest a bubble may be, from `KLyricsMetrics`.
  final double Function({required bool big}) bubbleMax;

  /// A translation is a bubble of its own that answers the line, and every
  /// line is then on the first side.
  final bool replies;
}

const double _radius = 22;
const double _replyRadius = 18;
const double _corner = 6;
const double _avatar = 34;

/// From this text scale on the bubbles take the width and lose the pictures.
const double _bigText = 1.6;

/// The row of the two-sided chat style around the words of a lyric line: the
/// bubble, its picture, the time above a new stanza and the repeat note under
/// it. A bubble is a new ground, so it only changes what `onSurface` and the
/// dim floor mean for the words inside it.
class ChatRow extends StatefulWidget {
  const ChatRow({
    super.key,
    required this.data,
    required this.style,
    required this.line,
    required this.phase,
    required this.dim,
    required this.align,
    required this.duration,
    required this.onTap,
    required this.words,
    this.reply,
    this.deck,
  });

  /// Set on the Now Playing deck: a low row is tighter and keeps to the
  /// bubble, and a right to left line stands on the right.
  final ({bool low, bool rtl})? deck;

  final LyricRow data;
  final ChatStyle style;
  final LyricLine line;
  final LyricPhase phase;
  final LyricsDim dim;
  final LyricsAlign align;
  final Duration duration;
  final VoidCallback onTap;

  /// The words, built under the bubble's theme.
  final WidgetBuilder words;

  /// The second bubble, when the style answers with the translation.
  final LyricReply? reply;

  @override
  State<ChatRow> createState() => _ChatRowState();
}

class _ChatRowState extends State<ChatRow> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    if (data.hidden) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final phase = widget.phase;
    final gap = widget.line.isGap;
    final big = MediaQuery.textScalerOf(context).scale(10) >= 10 * _bigText;
    final centered = widget.align == LyricsAlign.center;
    final replies = widget.style.replies;
    final second = data.second && !replies;
    final reply = widget.reply;
    final low = widget.deck?.low ?? false;
    final right = widget.deck?.rtl ?? false
        ? true
        : widget.align == LyricsAlign.style && second;

    final skin = widget.style.skin;
    final bubbles = lyricsSkinBubbles(scheme, skin);
    // A sung bubble of a skin colour keeps some of it over the neutral one.
    (Color, Color) sung(SkinColor? own, Color fill, Color ink) {
      final colour = lyricsSkinColour(own, scheme);
      return colour == null
          ? (fill, ink)
          : (
              Color.alphaBlend(
                colour.withValues(alpha: .24),
                scheme.surfaceContainerHighest,
              ),
              scheme.onSurface,
            );
    }

    final (Color fill, Color ink) = switch ((phase, second)) {
      (LyricPhase.current, false) => (bubbles.primary, bubbles.onPrimary),
      (LyricPhase.current, true) => (bubbles.tertiary, bubbles.onTertiary),
      (LyricPhase.past, false) => sung(
        skin?.primary,
        scheme.surfaceContainerHighest,
        scheme.onSurface,
      ),
      (LyricPhase.past, true) => sung(
        skin?.secondary,
        scheme.tertiaryContainer,
        scheme.onTertiaryContainer,
      ),
      (LyricPhase.upcoming, _) => (Colors.transparent, scheme.onSurface),
    };
    // Opacity of the words, and of the translation and reading under them.
    final strong = widget.dim == LyricsDim.strong;
    final (double words, double added) = switch (phase) {
      LyricPhase.current => (1, .8),
      LyricPhase.past => strong ? (.7, .7) : (1, .8),
      LyricPhase.upcoming => (.8, .8),
    };

    const round = Radius.circular(_radius);
    const sharp = Radius.circular(_corner);
    final tail = data.first || gap;
    final radius = BorderRadius.only(
      topLeft: tail && !right && !big && !centered ? sharp : round,
      topRight: tail && right && !big ? sharp : round,
      bottomLeft: round,
      bottomRight: round,
    );

    final current = phase == LyricPhase.current;
    final bubble = Semantics(
      button: true,
      selected: current,
      label: gap
          ? l10n.lyricsGapLabel
          : reply == null
          ? null
          : '${reply.original}, ${reply.text}',
      onTapHint: l10n.lyricsSeekHint(formatClock(widget.line.time)),
      child: KFocusRing(
        focused: _focused,
        // The 2 dp ring stands 3 dp away from the bubble, round with it.
        radius: radius + const BorderRadius.all(Radius.circular(5)),
        inset: 5,
        child: AnimatedContainer(
          key: chatBubbleKey,
          duration: widget.duration,
          curve: KMotion.lyricStepCurve,
          decoration: BoxDecoration(
            color: fill,
            borderRadius: radius,
            border: Border.all(
              color: phase == LyricPhase.upcoming
                  ? scheme.onSurface.withValues(alpha: .38)
                  : Colors.transparent,
              width: 1.5,
            ),
          ),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              onTap: widget.onTap,
              onFocusChange: (v) => setState(() => _focused = v),
              borderRadius: radius,
              focusColor: Colors.transparent,
              hoverColor: ink.withValues(alpha: .08),
              highlightColor: ink.withValues(alpha: .16),
              // A ripple on top would double the pressed tint.
              splashFactory: NoSplash.splashFactory,
              child: Padding(
                // 16 by 10 with the border.
                padding: EdgeInsets.symmetric(
                  horizontal: KSpace.x4 - 1.5,
                  vertical: (low ? 7 : 10) - 1.5,
                ),
                child: Theme(
                  data: theme.copyWith(
                    colorScheme: scheme.copyWith(
                      onSurface: ink,
                      // The bar of a translation still coming.
                      surfaceContainerHigh: ink.withValues(alpha: .2),
                      surfaceContainerHighest: ink.withValues(alpha: .35),
                    ),
                    extensions: [
                      ...theme.extensions.values,
                      LyricsDimFloor(words, added: added),
                    ],
                  ),
                  child: gap
                      ? ChatGapContent(
                          end: data.gapEnd!,
                          line: widget.line,
                          phase: phase,
                        )
                      : ExcludeSemantics(
                          excluding: reply != null,
                          child: Builder(builder: widget.words),
                        ),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    final note = theme.textTheme.labelMedium?.copyWith(
      color: scheme.onSurfaceVariant,
      fontWeight: FontWeight.w500,
    );
    final again = data.again;
    return Padding(
      padding: EdgeInsets.only(
        top: data.index == 0
            ? 0
            : tail
            ? 14
            : replies
            ? KSpace.x3
            : KSpace.x1,
      ),
      child: RepaintBoundary(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (data.header && !low)
              ExcludeSemantics(
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Text(
                    formatClock(widget.line.time),
                    textAlign: TextAlign.center,
                    style: note,
                  ),
                ),
              ),
            Row(
              textDirection: right ? TextDirection.rtl : TextDirection.ltr,
              mainAxisAlignment: centered
                  ? MainAxisAlignment.center
                  : MainAxisAlignment.start,
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: KSpace.x2,
              children: [
                if (!centered && !big)
                  SizedBox(
                    width: _avatar,
                    child: tail
                        ? ExcludeSemantics(
                            child: _Avatar(
                              art: widget.style.art,
                              second: second,
                            ),
                          )
                        : null,
                  ),
                Flexible(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: widget.style.bubbleMax(big: big),
                    ),
                    child: bubble,
                  ),
                ),
              ],
            ),
            if (again != null && widget.deck == null)
              ExcludeSemantics(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    big ? 6 : 48,
                    3,
                    big ? 6 : 48,
                    0,
                  ),
                  child: Text(
                    l10n.lyricsChatAgain(again),
                    textAlign: centered
                        ? TextAlign.center
                        : right
                        ? TextAlign.right
                        : TextAlign.left,
                    style: note,
                  ),
                ),
              ),
            if (reply != null) _reply(context, reply, big: big, alpha: added),
          ],
        ),
      ),
    );
  }

  /// The translation's bubble: on the right when the sides show, indented
  /// under its line when they do not, centred with it. The line's bubble
  /// speaks and takes the focus for both.
  Widget _reply(
    BuildContext context,
    LyricReply reply, {
    required bool big,
    required double alpha,
  }) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final upcoming = widget.phase == LyricPhase.upcoming;
    final ink = upcoming ? scheme.onSurface : scheme.onTertiaryContainer;
    const radius = BorderRadius.all(Radius.circular(_replyRadius));
    return Padding(
      padding: EdgeInsets.only(
        top: KSpace.x1,
        left: widget.align == LyricsAlign.start
            ? 20 + (big ? 0 : _avatar + KSpace.x2)
            : 0,
      ),
      child: Align(
        alignment: switch (widget.align) {
          LyricsAlign.style => Alignment.centerRight,
          LyricsAlign.start => Alignment.centerLeft,
          LyricsAlign.center => Alignment.center,
        },
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: widget.style.bubbleMax(big: big),
          ),
          child: ExcludeSemantics(
            child: AnimatedContainer(
              key: chatReplyKey,
              duration: widget.duration,
              curve: KMotion.lyricStepCurve,
              decoration: BoxDecoration(
                color: upcoming ? Colors.transparent : scheme.tertiaryContainer,
                borderRadius: radius,
                border: Border.all(
                  color: upcoming
                      ? scheme.onSurface.withValues(alpha: .38)
                      : Colors.transparent,
                  width: 1.5,
                ),
              ),
              child: Material(
                type: MaterialType.transparency,
                child: InkWell(
                  onTap: widget.onTap,
                  canRequestFocus: false,
                  borderRadius: radius,
                  hoverColor: ink.withValues(alpha: .08),
                  highlightColor: ink.withValues(alpha: .16),
                  splashFactory: NoSplash.splashFactory,
                  child: Padding(
                    // 14 by 8 with the border.
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14 - 1.5,
                      vertical: 8 - 1.5,
                    ),
                    child: AnimatedDefaultTextStyle(
                      duration: widget.duration,
                      curve: KMotion.lyricStepCurve,
                      style: lyricsFace(
                        theme.textTheme.bodyMedium!.copyWith(
                          fontSize: reply.size,
                          height: 1.4,
                          fontWeight: FontWeight.w500,
                          color: ink.withValues(alpha: alpha),
                        ),
                        reply.text,
                      ),
                      child: Text(
                        reply.text,
                        textDirection: reply.rtl ? TextDirection.rtl : null,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// One of two corners of the playing cover; a colour for a song without one.
class _Avatar extends StatelessWidget {
  const _Avatar({required this.art, required this.second});

  final TrackArt art;
  final bool second;

  /// How much of the cover one picture shows: 1 / [_zoom] of its side.
  static const double _zoom = 2.6;

  @override
  Widget build(BuildContext context) => ClipRRect(
    key: chatAvatarKey,
    borderRadius: KRadius.md,
    child: SizedBox.square(
      dimension: _avatar,
      child: art.coverKey == null && art.remote == null
          ? ColoredBox(
              color: KCoverPlaceholderColors.of(
                art.seed,
                Theme.of(context).brightness,
              ).fill,
            )
          : Transform.scale(
              scale: _zoom,
              alignment: second
                  ? const Alignment(.84, .92)
                  : const Alignment(-.76, -.84),
              child: TrackCover(
                art: art,
                size: CoverSize.thumb,
                dimension: _avatar,
                decodeSize: _avatar * _zoom,
                radius: BorderRadius.zero,
              ),
            ),
    ),
  );
}

/// Whole seconds of the stretch from [start] to [end], and those still to
/// come; only a [running] one listens to the position.
({int total, int left}) lyricGapSeconds(
  WidgetRef ref, {
  required Duration start,
  required Duration end,
  required bool running,
}) {
  int seconds(Duration d) => (d.inMilliseconds / 1000).ceil();
  final total = seconds(end - start);
  if (!running) return (total: total, left: total);
  final left = ref.watch(
    playbackPositionProvider.select((p) {
      final at = p.value?.position;
      return at == null ? total : seconds(end - at).clamp(0, total);
    }),
  );
  return (total: total, left: left);
}

/// Three dots that fill over a music-only stretch, and the seconds left.
class ChatGapContent extends ConsumerWidget {
  const ChatGapContent({
    super.key,
    required this.end,
    required this.line,
    required this.phase,
    this.timeStyle,
  });

  final Duration end;
  final LyricLine line;
  final LyricPhase phase;

  /// The seconds left; null: small, in the ink of the dots.
  final TextStyle? timeStyle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final (:total, :left) = lyricGapSeconds(
      ref,
      start: line.time,
      end: end,
      running: phase == LyricPhase.current,
    );
    final filled = switch (phase) {
      LyricPhase.past => 1.0,
      LyricPhase.upcoming => 0.0,
      LyricPhase.current =>
        MediaQuery.disableAnimationsOf(context) ? 0.0 : 1 - left / total,
    };
    final theme = Theme.of(context);
    final ink = theme.colorScheme.onSurface.withValues(
      alpha: theme.extension<LyricsDimFloor>()!.alpha,
    );
    final faint = ink.withValues(alpha: ink.a * .38);
    return ExcludeSemantics(
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 24),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: KSpace.x3,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 6,
              children: [
                for (var dot = 0; dot < 3; dot++)
                  _Dot(
                    fill: (filled * 3 - dot).clamp(0.0, 1.0),
                    ink: ink,
                    faint: faint,
                  ),
              ],
            ),
            if (phase != LyricPhase.past)
              Flexible(
                child: Text(
                  l10n.lyricsChatGapLeft(left),
                  style:
                      (timeStyle ??
                              theme.textTheme.bodyMedium?.copyWith(
                                color: ink,
                                fontWeight: FontWeight.w500,
                              ))
                          ?.copyWith(
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Dot extends StatelessWidget {
  const _Dot({required this.fill, required this.ink, required this.faint});

  final double fill;
  final Color ink;
  final Color faint;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: 10,
    child: DecoratedBox(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          begin: Alignment.bottomCenter,
          end: Alignment.topCenter,
          colors: [ink, ink, faint, faint],
          stops: [0, fill, fill, 1],
        ),
      ),
    ),
  );
}
