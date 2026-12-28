import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../foundation/format/duration_clock.dart';
import '../../../media/domain/track_art.dart';
import '../../../media/domain/track_id.dart';
import '../../../playback/state/track_info_providers.dart';
import '../../../plugins/domain/package/lyrics_spec.dart';
import '../../../text/domain/line_reading.dart';
import '../../domain/code_name.dart';
import '../../domain/lyric_speaker.dart';
import '../../domain/lyrics.dart';
import '../../domain/lyrics_display_prefs.dart';
import '../../domain/reading/reading_prefs.dart';
import '../../domain/translation/translation_size.dart';
import '../../state/lyrics_code_art_provider.dart' show codeArtBox;
import '../../state/lyrics_settings.dart';
import '../../state/reading/reading_settings.dart';
import '../../state/translation/translation_settings.dart';
import '../lyric_sweep.dart';
import '../lyric_typing.dart';
import '../reading/reading_text_styles.dart' show toKRubySpans;
import '../translation/line_translation.dart';
import 'code_art.dart';
import 'code_caret.dart';
import 'code_colors.dart';
import 'code_font.dart';
import 'code_gap.dart';
import 'code_ground.dart';
import 'code_skin.dart';
import 'lyric_rows.dart';
import 'lyrics_skin_paint.dart';
import 'lyrics_style_look.dart';
import 'lyrics_word_mark.dart';
import 'when_passed.dart';

export 'code_font.dart' show codeFontFamily;
export 'code_gap.dart' show codeGapCaretKey, codeGapKey;

/// Finds the tinted box of a row (tests read it).
const Key codeRowKey = ValueKey('code-row');

/// Finds the number of a line.
const Key codeNumberKey = ValueKey('code-number');

/// The code and the comments against the words, and their smallest sizes.
const double _codeShare = 0.7;
const double _codeMin = 13;
const double _commentMin = 14;

/// The code and the comments grow no further with large text.
const double _codeMaxTextScale = 1.3;

const double _numberWidth = 40;

const EdgeInsets _rowPadding = EdgeInsets.only(right: 14, top: 3, bottom: 3);

/// Opacity of a sung line by its distance from the current one; one not sung
/// shows only while the user scrolls.
const List<double> _fadeLight = [1, 0.9, 0.8, 0.64, 0.58];
const double _browsed = 0.8;
const double _deckFaintest = 0.72;

/// Opacity of the unsung part of the sung line with the hint on.
const double codeHintUnsung = 0.72;

/// How a statement is laid out: its words beside the call, [hang]ing under
/// their first letter or all in [one] row, or [broken] onto rows of their own.
enum CodeShape { hang, one, broken }

/// The shape of a statement by the width of its [head], of the [whole] of it
/// in one row and of the [column]; [own]: the words ask for their own row
/// (right to left, or with readings above them). Taken from the whole line, so
/// it holds while the words are typed.
CodeShape codeShape({
  required double head,
  required double whole,
  required double column,
  bool own = false,
}) => own
    ? CodeShape.broken
    : head <= column * 0.24
    ? CodeShape.hang
    : whole <= column
    ? CodeShape.one
    : CodeShape.broken;

/// The words with the quote marks of the statement, [mark], turned into the
/// other pair, on screen only: each stays one UTF-16 unit, so word times still
/// hold.
String codeQuotes(String text, [String mark = '"']) {
  if (mark != '"' && mark != '“') return text;
  final pair = mark == '"' ? const ['“', '”'] : const ['‘', '’'];
  var open = true;
  return text.replaceAllMapped(RegExp('["“”]'), (match) {
    final turned = switch (match[0]) {
      '“' => pair[0],
      '”' => pair[1],
      _ => open ? pair[0] : pair[1],
    };
    open = !open;
    return turned;
  });
}

/// Where the caret stands: [cell] in the coordinates of [sweep], which is in
/// [row]. [timed]: it follows the singer; else it only marks the end of the
/// line.
typedef CodeCaretMoved = void Function(
  int index,
  RenderBox sweep,
  Rect cell, {
  required RenderObject row,
  required bool timed,
});

/// What a row of code outside the synced list is made of: nothing to press,
/// none of what the other styles draw.
LyricsRowParts codeRowParts({
  required int index,
  required LyricLine line,
  required LyricPhase phase,
  required LyricsDim dim,
  required double size,
  required double column,
  required int active,
  required TrackId? trackId,
  required LineTranslation? translation,
  required LineReading? reading,
  required ReadingSize readingSize,
  required Locale? locale,
  ValueListenable<Duration>? clock,
}) => LyricsRowParts(
  index: index,
  line: line,
  phase: phase,
  dim: dim,
  align: LyricsAlign.start,
  size: size,
  duration: Duration.zero,
  onTap: () {},
  words: (_) => const SizedBox.shrink(),
  reply: null,
  replies: false,
  ruby: false,
  nextRuby: false,
  art: TrackArt.none,
  bubbleMax: ({required big}) => double.infinity,
  active: AlwaysStoppedAnimation(active),
  trackId: trackId,
  column: column,
  translation: translation,
  reading: reading,
  readingSize: readingSize,
  locale: locale,
  clock: clock,
);

/// Marks rows drawn for a still picture.
class CodeStillScope extends InheritedWidget {
  const CodeStillScope({super.key, required super.child});

  @override
  bool updateShouldNotify(CodeStillScope oldWidget) => false;
}

/// The row of one line written as code.
class CodeRow extends ConsumerStatefulWidget {
  const CodeRow({
    super.key,
    required this.parts,
    required this.data,
    this.browsing,
    this.onCaret,
    this.pressable = true,
    this.awake = true,
    this.drawing = const CodeDrawing(),
  });

  /// What a skin changes.
  final CodeDrawing drawing;

  final LyricsRowParts parts;
  final LyricRow data;

  /// Which way the sung line lies while the user has the scroll.
  final ValueListenable<KLocateSide>? browsing;

  /// Told where the caret of line `index` stands.
  final CodeCaretMoved? onCaret;

  /// A row of a list, which fades with the lines around it and seeks when
  /// pressed; else it stands as its phase says.
  final bool pressable;

  /// Somebody can see it: the caret may blink.
  final bool awake;

  @override
  ConsumerState<CodeRow> createState() => _CodeRowState();
}

class _CodeRowState extends ConsumerState<CodeRow> {
  CodeBlink? _blink;
  bool _hovered = false;
  bool _pressed = false;
  bool _focused = false;

  /// On the deck: the words and the row of them the caret is in.
  final _words = GlobalKey();
  final _caretRow = ValueNotifier(0);
  double _wordRow = 0;

  LyricsRowParts get _parts => widget.parts;

  bool get _current => _parts.phase == LyricPhase.current;

  LyricsList get _list => widget.drawing.list;
  CodeFace get _face => widget.drawing.face;

  @override
  void dispose() {
    _blink?.dispose();
    _caretRow.dispose();
    super.dispose();
  }

  /// The caret's blink: only the sung line has one, still with animations off.
  CodeBlink? _blinkNow(BuildContext context) {
    if (!_current) {
      _blink?.dispose();
      return _blink = null;
    }
    final blink = _blink ??= CodeBlink();
    blink.allowed =
        widget.awake &&
        !MediaQuery.disableAnimationsOf(context) &&
        TickerMode.valuesOf(context).enabled;
    return blink;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final translation = _parts.translation?.text;
    final original =
        _parts.reading?.shownText(_parts.line.text) ?? _parts.line.text;
    final label = _parts.line.isGap
        ? l10n.lyricsGapLabel
        : translation == null
        ? original
        : '$original, $translation';
    final browsing = widget.browsing;
    final blink = _blinkNow(context);
    final changes = Listenable.merge([_parts.active, ?browsing]);
    bool browsed() => (browsing?.value ?? KLocateSide.none) != KLocateSide.none;
    // A line nobody has sung yet, or a sung one the skin hides, is laid out
    // whole and not shown.
    final upcoming =
        _parts.phase == LyricPhase.upcoming &&
        _list.upcoming == LyricsOtherLines.hide;
    final gone =
        _parts.phase == LyricPhase.past && _list.past == LyricsOtherLines.hide;

    Widget faded(Widget statement) {
      if (!widget.pressable) {
        return upcoming ? Opacity(opacity: 0, child: statement) : statement;
      }
      return ListenableBuilder(
        listenable: changes,
        child: statement,
        builder: (context, child) {
          var opacity = _opacity(browsed());
          if ((_hovered || _pressed) &&
              !(upcoming || gone) &&
              opacity < _browsed) {
            opacity = _browsed;
          }
          return AnimatedOpacity(
            opacity: opacity,
            // A line that goes out of sight, as after a seek back, is gone at
            // once: a fade would show what is not typed yet.
            duration: opacity == 0 || _current
                ? Duration.zero
                : _parts.duration,
            curve: KMotion.lyricStepCurve,
            child: child,
          );
        },
      );
    }

    // The column the row, its hover, focus and taps are held to.
    Widget column(Widget child) => Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          maxWidth: KLyricsMetrics.codeMaxColumn,
        ),
        child: child,
      ),
    );

    // Built once here: a line change only turns the opacity of its words.
    final colorScheme = Theme.of(context).colorScheme;
    Widget content = KGroundAccent(
      // A skin without a ground of its own still colours the caret and bar.
      seed: widget.drawing.palette(colorScheme) == null
          ? lyricsSkinPrimary(widget.drawing.skin, colorScheme)
          : null,
      builder: (context, ground) {
        final scheme = Theme.of(context).colorScheme;
        final skin = widget.drawing.palette(scheme);
        final accent = skin?.accent ?? ground;
        CodeColors over(List<Color> grounds) => codeColors(
          scheme,
          accent: accent,
          grounds: grounds,
          phase: _parts.phase,
          dim: _parts.dim,
          skin: skin,
          marker: _list.activeLine == CodeActiveLine.marker,
        );
        Widget written(BuildContext context, CodeColors colors) =>
            _content(context, accent, skin, colors, blink, faded);
        // A skin paints its own ground, so the cover's changes nothing.
        return skin == null
            ? KGroundColors<CodeColors>(resolve: over, builder: written)
            : written(context, over(skin.measured));
      },
    );
    if (!widget.pressable) {
      return column(
        Semantics(
          container: true,
          label: _parts.line.isGap ? null : label,
          child: ExcludeSemantics(child: content),
        ),
      );
    }

    final onSurface = Theme.of(context).colorScheme.onSurface;
    return RepaintBoundary(
      child: column(
        Semantics(
          container: true,
          button: true,
          selected: _current,
          label: label,
          onTap: _parts.onTap,
          onTapHint: l10n.lyricsSeekHint(formatClock(_parts.line.time)),
          child: ExcludeSemantics(
            child: ListenableBuilder(
              listenable: changes,
              child: content,
              // A line nobody can see takes no tap; a screen reader's still
              // does.
              builder: (context, child) => InkWell(
                onTap: !(upcoming || gone) || browsed() ? _parts.onTap : null,
                excludeFromSemantics: true,
                hoverColor: onSurface.withValues(alpha: .08),
                highlightColor: onSurface.withValues(alpha: .16),
                onHover: (on) => setState(() => _hovered = on),
                onHighlightChanged: (on) => setState(() => _pressed = on),
                onFocusChange: (on) => setState(() => _focused = on),
                child: lyricsSkinTrack(
                  widget.drawing.skin,
                  (context, scheme) => DecoratedBox(
                    position: DecorationPosition.foreground,
                    decoration: BoxDecoration(
                      border: _focused
                          ? Border.all(
                              color:
                                  widget.drawing.palette(scheme)?.accent ??
                                  scheme.primary,
                              width: 2,
                            )
                          : null,
                    ),
                    child: child,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  double _opacity(bool browsed) {
    final distance = _parts.active.value - _parts.index;
    if (distance == 0) return 1;
    if (!browsed) {
      final hidden = distance < 0 ? _list.upcoming : _list.past;
      if (hidden == LyricsOtherLines.hide) return 0;
    } else if (distance < 0) {
      return _browsed;
    }
    final set = switch (_parts.dim) {
      LyricsDim.off => 1.0,
      LyricsDim.strong => codeFaintest,
      LyricsDim.light =>
        _fadeLight[distance.abs().clamp(0, _fadeLight.length - 1)],
    };
    // A skin's colours may not take as much fading as the theme's.
    final floor = widget.drawing
        .palette(Theme.of(context).colorScheme)
        ?.faintest;
    var faded = floor != null && set < floor ? floor : set;
    // Low on the deck a sung line still reads.
    if (_parts.deck != null && faded < _deckFaintest) faded = _deckFaintest;
    return browsed && faded < _browsed ? _browsed : faded;
  }

  Widget _content(
    BuildContext context,
    Color accent,
    CodePalette? skin,
    CodeColors colors,
    CodeBlink? blink,
    Widget Function(Widget) faded,
  ) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final scaler = MediaQuery.textScalerOf(context);
    final big = scaler.scale(10) > 10 * _codeMaxTextScale;
    final base = theme.textTheme.bodyLarge!;
    final app = base.fontFamily;
    final style = TextStyle(
      fontFamily: _face.family ?? app,
      fontFamilyFallback: [?app],
      letterSpacing: 0,
      fontWeight: FontWeight.w400,
      color: colors.code,
      locale: _parts.locale,
    );
    // Large text grows the code less than the words.
    double capped(double size) {
      final scaled = scaler.scale(size);
      final cap = size * _codeMaxTextScale;
      return scaled > cap ? size * cap / scaled : size;
    }

    // Rounded: 0.8 of 0.7 is to be 0.56.
    final share = (_face.scale * _codeShare * 100).roundToDouble() / 100;
    final codeSize = capped(
      (_parts.size * share).clamp(_codeMin, double.infinity),
    );
    // At the medium of the user's own sizes.
    final commentBase = (_parts.size * share).clamp(
      _commentMin,
      double.infinity,
    );
    final numbered = !big && _list.numbers;
    // Ruled paper: every part of a row is as tall as one line of its words.
    final step = _list.texture == CodeTexture.ruled && skin?.pattern != null
        ? scaler.scale(_parts.size * _face.scale) * _face.rowHeight
        : null;
    var padding = numbered
        ? _rowPadding
        : _rowPadding.add(const EdgeInsets.only(left: 18));
    if (step != null) {
      padding = padding.subtract(
        EdgeInsets.only(top: _rowPadding.top, bottom: _rowPadding.bottom),
      );
    }
    final number = style.copyWith(
      fontSize: capped(12),
      color: _current
          ? skin?.text ?? scheme.onSurface
          // Not the row's colour, which for a line to come is the words'.
          : skin?.code ?? scheme.onSurfaceVariant,
    );
    final comment = style.copyWith(
      fontSize: capped(commentBase),
      height: 1.4,
      fontWeight: FontWeight.w500,
      color: colors.comment,
    );

    final row = Padding(
      padding: padding,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (numbered)
            SizedBox(
              width: _numberWidth,
              child: Padding(
                padding: const EdgeInsets.only(right: 12, top: 4),
                child: Text(
                  '${_parts.index + 1}',
                  key: codeNumberKey,
                  textAlign: TextAlign.right,
                  maxLines: 1,
                  softWrap: false,
                  style: number,
                ),
              ),
            ),
          Expanded(
            child: faded(
              _parts.line.isGap
                  ? _gap(
                      context,
                      step == null
                          ? comment
                          : comment.copyWith(
                              height: step / scaler.scale(comment.fontSize!),
                            ),
                      accent,
                      blink,
                      step: step,
                    )
                  : _statement(
                      context,
                      style: style,
                      codeSize: codeSize,
                      comment: comment,
                      commentAt: (ratio) => capped(commentBase * ratio),
                      skin: skin,
                      colors: colors,
                      accent: accent,
                      blink: blink,
                      column: _columnWidth(numbered: numbered),
                      big: big,
                      step: step,
                      room:
                          (_parts.deck?.limit ?? double.infinity) -
                          padding.vertical,
                    ),
            ),
          ),
        ],
      ),
    );
    return _marked(row, accent, skin, numbered: numbered, step: step);
  }

  /// [row] with what marks the sung line.
  Widget _marked(
    Widget row,
    Color accent,
    CodePalette? skin, {
    required bool numbered,
    required double? step,
  }) {
    final fill = skin == null
        ? accent.withValues(alpha: codeBandAlpha)
        : skin.line;
    final bar = Border(left: BorderSide(color: accent, width: 3));
    final active = _list.activeLine;
    if (step != null) {
      row = CustomPaint(
        painter: CodeRuledPainter(
          step: step,
          lines: skin!.pattern!,
          margin: numbered ? _numberWidth - 7 : null,
          marginColour: accent.withValues(alpha: .55),
        ),
        child: row,
      );
    }
    if (active == CodeActiveLine.fill) {
      return Stack(
        children: [
          Positioned.fill(
            left: numbered ? 32 : 6,
            right: 8,
            child: DecoratedBox(
              key: codeRowKey,
              decoration: _current
                  ? BoxDecoration(
                      color: fill,
                      borderRadius: const BorderRadius.all(Radius.circular(16)),
                    )
                  : const BoxDecoration(),
            ),
          ),
          Padding(
            padding: EdgeInsets.symmetric(vertical: step == null ? 2 : 0),
            child: row,
          ),
        ],
      );
    }
    return DecoratedBox(
      key: codeRowKey,
      decoration: !_current || active == CodeActiveLine.none
          ? const BoxDecoration()
          : switch (active) {
              CodeActiveLine.marker => BoxDecoration(border: bar),
              CodeActiveLine.fade => BoxDecoration(
                gradient: fill == null
                    ? null
                    : LinearGradient(colors: [fill, fill.withValues(alpha: 0)]),
                border: bar,
              ),
              _ => BoxDecoration(color: fill, border: bar),
            },
      child: row,
    );
  }

  double _columnWidth({required bool numbered}) =>
      _parts.column - _rowPadding.horizontal - (numbered ? _numberWidth : 18);

  /// A stretch without words: eight cells that fill and the seconds left. One
  /// too short to count is an empty row.
  Widget _gap(
    BuildContext context,
    TextStyle comment,
    Color accent,
    CodeBlink? blink, {
    required double? step,
  }) {
    final end = widget.data.gapEnd;
    final height = step ?? _parts.size * _face.scale * _face.rowHeight;
    return ConstrainedBox(
      constraints: BoxConstraints(minHeight: height),
      child: end == null
          ? null
          : Align(
              alignment: AlignmentDirectional.centerStart,
              child: CodeGap(
                end: end,
                line: _parts.line,
                phase: _parts.phase,
                style: comment,
                accent: accent,
                caret: blink,
                comment: _list.comment,
              ),
            ),
    );
  }

  Widget _statement(
    BuildContext context, {
    required TextStyle style,
    required double codeSize,
    required TextStyle comment,
    required double Function(double ratio) commentAt,
    required CodePalette? skin,
    required CodeColors colors,
    required Color accent,
    required CodeBlink? blink,
    required double column,
    required bool big,
    required double? step,
    required double room,
  }) {
    final trackId = _parts.trackId;
    // A still picture reads nothing of the user's.
    final still =
        context.getInheritedWidgetOfExactType<CodeStillScope>() != null;
    final info = trackId == null || still
        ? null
        : ref.watch(trackInfoProvider(trackId)).value;
    final name = codeName(
      lyricSpeaker(
        title: info?.title ?? '',
        artist: info?.artist,
        artists: info?.artists ?? const [],
      ),
    );
    // The call goes by the words as sung, whatever is shown for them.
    final call = codeFunction(_parts.line.text, widget.drawing.functions);
    final statement = _list.statement;
    final reading = _parts.reading;
    final translation = _parts.translation;
    final translated = translation?.text;
    final replace = translated != null && translation!.replace;
    final original = reading?.shownText(_parts.line.text) ?? _parts.line.text;
    final text = codeQuotes(replace ? translated : original, statement.open);
    final ruby = !replace && reading != null && reading.hasRuby
        ? toKRubySpans(reading.ruby)
        : const <KRubySpan>[];
    // A translation has no word times of its own.
    final words = replace
        ? const <LyricWord>[]
        : lyricShownWords(_parts.line.words, _parts.line.text, original);
    final direction = lyricDirectionOf(text);
    final rtl = direction == TextDirection.rtl;
    final deck = _parts.deck;

    final small = style.copyWith(fontSize: codeSize);
    final app = Theme.of(context).textTheme.bodyLarge!.fontFamily;
    final face = codeWriting(style, text, app).copyWith(
      fontSize: _parts.size * _face.scale,
      height: _face.rowHeight,
      fontWeight: _face.weight,
      color: colors.words,
    );
    // On the deck the words roll: every row of them is one height, that of a
    // row with readings when there are some.
    final size = MediaQuery.textScalerOf(context).scale(face.fontSize!);
    final deckRow = deck == null
        ? null
        : kRollRowHeight(
            size,
            ratio: _face.rowHeight,
            ruby: ruby.isEmpty
                ? 0
                : size *
                      _parts.readingSize.lineScale /
                      _face.scale *
                      KRubyText.rubySizeRatio,
          );
    final lyric = deckRow == null ? face : face.copyWith(height: 1);
    final strut = deckRow == null
        ? null
        : kRollStrut(face, deckRow, MediaQuery.textScalerOf(context));
    // A marker lies behind the words alone, and shows as far as they are typed.
    final marker = _current && _list.activeLine == CodeActiveLine.marker
        ? skin?.line
        : null;
    // With a marked word the same marker is a bar behind the letters, where the
    // tint of the word does not reach it.
    final behind = _list.activeWord == null ? null : marker;
    final inked = behind == null ? marker : null;
    final unmarked = inked == null ? null : Colors.transparent;
    final quote = style.copyWith(
      fontSize: lyric.fontSize,
      height: _face.rowHeight,
      color: colors.code,
    );
    final nameStyle = codeWriting(
      TextStyle(color: colors.name, fontWeight: FontWeight.w500),
      name,
      app,
    );
    final callStyle = codeWriting(
      TextStyle(color: colors.call, fontWeight: FontWeight.w500),
      call,
      app,
    );
    // A side of the statement, its names filled in, in one pass.
    List<TextSpan> filled(String side) => [
      for (final piece in _pieces(side))
        switch (piece) {
          '{artist}' => TextSpan(text: name, style: nameStyle),
          '{fn}' => TextSpan(text: call, style: callStyle),
          _ => TextSpan(text: piece),
        },
    ];
    // The height that makes a row of code alone one step tall.
    final stepped = step == null
        ? null
        : step / MediaQuery.textScalerOf(context).scale(codeSize);
    final head = TextSpan(
      style: small.copyWith(
        height: stepped ?? lyric.fontSize! * _face.rowHeight / codeSize,
      ),
      children: filled(statement.head),
    );
    final tail = filled(statement.tail);
    final close = [for (final span in tail) span.text].join();

    // The words and, on their row, what closes them: the statement too, unless
    // it takes a row of its own.
    final own =
        rtl ||
        ruby.isNotEmpty ||
        statement.close.length + statement.tail.length > 4;
    final ending = own ? statement.close : '${statement.close}$close';
    // With animations off nothing is typed; a marked word still follows the
    // voice, so the clock runs over words that are all there.
    final calm = MediaQuery.disableAnimationsOf(context);
    final spans = lyricTypedSpans(
      '$text$ending',
      calm ? const [] : words,
      ruby: ruby,
    );
    final hint = !still && ref.watch(lyricsHintProvider);
    // The row that closes a statement of its own row is typed when the last
    // word ends, and the caret goes there with it.
    final end = spans.isEmpty ? Duration.zero : spans.last.end;
    final clocked = words.isNotEmpty && _parts.clock != null;
    final timed = clocked && !calm;
    final caretImage = CodeArtScope.of(context, _list.caretImage);
    // What the sung line paints under its words.
    final under = switch (_list.activeLine) {
      CodeActiveLine.none => null,
      CodeActiveLine.marker => skin?.line,
      _ => skin == null ? accent.withValues(alpha: codeBandAlpha) : skin.line,
    };
    final scheme = Theme.of(context).colorScheme;
    KSweepMark? wordMark(List<Color> grounds) => !clocked || !_current
        ? null
        : lyricsWordMark(
            _list.activeWord,
            scheme,
            text: colors.words,
            accent: accent,
            grounds: [
              ...grounds,
              if (under != null)
                for (final ground in grounds) Color.alphaBlend(under, ground),
            ],
            unsung: hint || _list.upcoming == LyricsOtherLines.dim
                ? codeHintUnsung
                : 0,
          );
    Widget swept(
      Widget child, {
      required List<KSweepSpan> spans,
      List<KRubySpan> ruby = const [],
      bool closing = false,
      bool sentence = false,
      KSweepMark? mark,
    }) => KTextSweep(
      // Anew as it becomes the sung one, so its dimming is there at once.
      key: ValueKey(_current),
      spans: spans,
      position: _current ? _parts.clock : null,
      unsung: hint || _list.upcoming == LyricsOtherLines.dim
          ? codeHintUnsung
          : 0,
      ruby: ruby,
      behind: sentence ? behind : null,
      // As the marker without a marked word: typed, and under the words alone.
      behindSwept: true,
      behindTail: ending.length,
      mark: mark?.on(lyricSweepSpans(words)),
      caret: blink == null
          ? null
          : codeCaret(
              blink,
              accent,
              shape: _list.caret,
              image: caretImage,
              fontSize: MediaQuery.textScalerOf(context).scale(lyric.fontSize!),
              clock: calm ? null : _parts.clock,
              end: own && close.isNotEmpty ? end : null,
              closing: closing,
              moved: (sweep, cell) {
                if (!mounted || !_current) return;
                blink.moved();
                _follow(sweep, cell);
                widget.onCaret?.call(
                  _parts.index,
                  sweep,
                  cell,
                  row: context.findRenderObject()!,
                  timed: timed,
                );
              },
            ),
      child: child,
    );
    final closingQuote = TextSpan(
      text: statement.close,
      style: quote.copyWith(backgroundColor: unmarked),
    );
    // The words as one row draws them: what is measured is what is drawn.
    final sentence = TextSpan(
      style: lyric,
      children: [
        TextSpan(
          text: text,
          style: TextStyle(backgroundColor: inked),
        ),
        closingQuote,
        if (!own)
          TextSpan(
            style: small.copyWith(height: null, backgroundColor: unmarked),
            children: tail,
          ),
      ],
    );
    Widget marked(TextStyle lettering, KSweepMark? mark) => swept(
      sentence: true,
      spans: spans,
      ruby: ruby,
      mark: mark,
      ruby.isNotEmpty
          ? KRubyText(
              text,
              spans: ruby,
              strutStyle: strut,
              style: lettering.copyWith(backgroundColor: inked),
              readingScale: _parts.readingSize.lineScale / _face.scale,
              rubyColor: colors.code,
              locale: _parts.locale,
              textDirection: direction,
              trailing: closingQuote,
            )
          : Text.rich(
              TextSpan(style: lettering, children: sentence.children),
              strutStyle: strut,
              locale: _parts.locale,
              textDirection: direction,
            ),
    );
    Widget written(TextStyle lettering) {
      if (_list.activeWord == null) return marked(lettering, null);
      // A skin paints its own ground, so the cover's changes nothing.
      if (skin != null) return marked(lettering, wordMark(skin.measured));
      return KGroundColors<KSweepMark?>(
        resolve: wordMark,
        builder: (_, mark) => marked(lettering, mark),
      );
    }

    // A glow reaches past the letters, where the sweep would cut it and show
    // what is not typed yet: it comes on once the line is typed to its end.
    // A shadow moves nothing.
    final sung = _current && _list.glow > 0
        ? WhenPassed(
            clock: timed ? _parts.clock : null,
            end: end,
            builder: (typed) => written(
              typed
                  ? lyric.copyWith(
                      shadows: [
                        Shadow(
                          color: accent.withValues(alpha: .6),
                          blurRadius: _list.glow * 2,
                        ),
                      ],
                    )
                  : lyric,
            ),
          )
        : written(lyric);
    final opening = Text(statement.open, style: quote, strutStyle: strut);
    final headText = Text.rich(
      head,
      maxLines: 1,
      softWrap: false,
      // On ruled paper, on the words' baseline: apart, the row passes a line.
      strutStyle:
          strut ??
          (step == null
              ? null
              : StrutStyle.fromTextStyle(quote, forceStrutHeight: true)),
    );

    final whole =
        _width(context, head) +
        _width(context, TextSpan(text: statement.open, style: quote)) +
        _width(context, sentence);
    final shape = codeShape(
      head: _width(context, head),
      whole: whole,
      column: column,
      own: own,
    );
    // What stands before the words on their rows.
    final lead = switch (shape) {
      CodeShape.hang || CodeShape.one => _width(context, head),
      CodeShape.broken => rtl || big ? 0.0 : lyric.fontSize!,
    };
    final quoteWidth = _width(
      context,
      TextSpan(text: statement.open, style: quote),
    );
    final tailRow = own && close.isNotEmpty
        ? TextSpan(
            style: small.copyWith(height: stepped),
            children: tail,
          )
        : null;
    // Where the last row ends, from the whole line: the picture is laid over
    // it, so nothing moves when it comes. Not on the card's sung line.
    double? after;
    if (_list.pictures.isNotEmpty &&
        !big &&
        !rtl &&
        _parts.phase != LyricPhase.upcoming &&
        !(_current && _parts.deck != null) &&
        (widget.pressable || !_current)) {
      if (tailRow != null) {
        after = _width(context, tailRow) + 10;
      } else if (!own) {
        final before = lead + quoteWidth;
        after = before + _lastRow(context, sentence, column - before) + 10;
      }
      if (after != null && after + codeArtBox > column) after = null;
    }
    final picture = after == null ? null : _picture(context);
    Widget pictured(Widget line) => picture == null
        ? line
        : Stack(
            fit: StackFit.passthrough,
            // It is taller than the row that closes a statement.
            clipBehavior: Clip.none,
            children: [
              line,
              Positioned(
                left: after,
                bottom: 0,
                width: codeArtBox,
                height: codeArtBox,
                // With the line typed to its end.
                child: WhenPassed(
                  clock: _current && timed ? _parts.clock : null,
                  end: end,
                  builder: (typed) => typed
                      ? RawImage(image: picture, fit: BoxFit.contain)
                      : const SizedBox.shrink(),
                ),
              ),
            ],
          );
    final lines = switch (shape) {
      CodeShape.hang || CodeShape.one => <Widget>[
        pictured(
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              headText,
              opening,
              Flexible(child: sung),
            ],
          ),
        ),
      ],
      CodeShape.broken => <Widget>[
        Text.rich(
          TextSpan(
            style: TextStyle(height: step == null ? 1.5 : null),
            children: [head],
          ),
        ),
        _guided(
          skin,
          x: lead > 0 ? 6 : 0,
          // A row alone takes the picture, else its closing row does.
          (tailRow == null ? pictured : (Widget line) => line)(
            Padding(
              padding: EdgeInsetsDirectional.only(start: lead),
              child: Row(
                textDirection: direction,
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  opening,
                  Flexible(child: sung),
                ],
              ),
            ),
          ),
        ),
        if (tailRow != null)
          pictured(
            swept(
              Text.rich(tailRow, strutStyle: strut),
              spans: [
                KSweepSpan(start: end, end: end, from: 0, to: close.length),
              ],
              closing: true,
            ),
          ),
      ],
    };

    const medium = TranslationSize.medium;
    Widget commented(String text, double ratio) => Text.rich(
      TextSpan(
        style: codeWriting(comment, text, app).copyWith(
          fontSize: commentAt(ratio),
          height: step == null
              ? null
              : step / MediaQuery.textScalerOf(context).scale(commentAt(ratio)),
        ),
        children: [
          TextSpan(text: _list.comment.before),
          TextSpan(text: text),
          TextSpan(text: _list.comment.after),
        ],
      ),
      // Under right to left words they stand on their side.
      textAlign: rtl ? TextAlign.right : null,
    );
    final readingText = reading != null && reading.hasText
        ? reading.text
        : null;
    final indent = shape == CodeShape.hang
        ? _width(context, head)
        : shape == CodeShape.broken && !rtl && !big
        ? lyric.fontSize!
        : 0.0;
    final translationSize = still ? medium : ref.watch(translationSizeProvider);
    final readingSize = still
        ? ReadingSize.medium
        : ref.watch(readingSizeProvider);
    final comments = [
      if (replace)
        (
          KRollKind.original,
          original,
          translationSize.replacedOriginal / medium.replacedOriginal,
        ),
      if (readingText != null)
        (
          KRollKind.reading,
          readingText,
          readingSize.lineScale / ReadingSize.medium.lineScale,
        ),
      if (!replace && translated != null)
        (
          KRollKind.translation,
          translated,
          translationSize.translation / medium.translation,
        ),
    ];
    Widget beside(List<Widget> children) => Padding(
      padding: EdgeInsetsDirectional.only(
        start: indent,
        bottom: step == null ? 2 : 0,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );
    Widget stacked(List<Widget> children, {Key? key}) => Column(
      key: key,
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    );
    if (deck == null) {
      return stacked([
        stacked(lines),
        if (comments.isNotEmpty)
          beside([
            for (final (_, text, ratio) in comments) commented(text, ratio),
          ]),
      ]);
    }
    final scaler = MediaQuery.textScalerOf(context);
    _wordRow = deckRow!;
    final position = deck.positionFor(
      current: _current,
      sung: _parts.active.value > _parts.index,
    );
    int passed(int rows) {
      final at = position?.value;
      final length = (deck.range.to - deck.range.from).inMicroseconds;
      if (at == null || length <= 0) return 0;
      return ((at - deck.range.from).inMicroseconds / length * rows).floor();
    }

    // The name of the call stays over words on rows of their own.
    final headed = shape == CodeShape.broken;
    return KRollRows(
      limit: room,
      moves: Listenable.merge([position, _caretRow]),
      onRolls: deck.onRolls,
      children: [
        if (headed) lines.first,
        KRollText(
          kind: KRollKind.words,
          row: _wordRow,
          size: size,
          family: lyric.fontFamily,
          sung: (rows) => _current && timed ? _caretRow.value : passed(rows),
          child: stacked(headed ? lines.sublist(1) : lines, key: _words),
        ),
        for (final (kind, text, ratio) in comments)
          KRollText(
            kind: kind,
            row: (scaler.scale(commentAt(ratio)) * 1.4).roundToDouble(),
            most: 1,
            sung: passed,
            child: beside([commented(text, ratio)]),
          ),
      ],
    );
  }

  /// Notes the row of the words the caret is in.
  void _follow(RenderBox sweep, Rect cell) {
    final words = _words.currentContext?.findRenderObject();
    if (_parts.deck == null || words == null || !sweep.attached) return;
    final at = MatrixUtils.transformRect(sweep.getTransformTo(words), cell);
    _caretRow.value = math.max(0, at.center.dy ~/ _wordRow);
  }

  static final _names = RegExp(r'\{(artist|fn)\}');

  /// [side] cut around the names it asks for, each kept as a piece.
  static List<String> _pieces(String side) {
    final pieces = <String>[];
    var from = 0;
    for (final match in _names.allMatches(side)) {
      if (match.start > from) pieces.add(side.substring(from, match.start));
      pieces.add(match[0]!);
      from = match.end;
    }
    if (from < side.length) pieces.add(side.substring(from));
    return pieces;
  }

  /// The picture of this line: about one line in three has one, always the
  /// same one.
  ui.Image? _picture(BuildContext context) {
    final pictures = _list.pictures;
    final hash = codeHash(_parts.line.text) >> 5;
    return hash % 3 != 0
        ? null
        : CodeArtScope.of(context, pictures[(hash >> 4) % pictures.length]);
  }

  /// [child] with the indent guide of the block it is in, [x] from its left.
  Widget _guided(CodePalette? skin, Widget child, {required double x}) =>
      _list.texture == CodeTexture.guides && skin?.pattern != null
      ? CustomPaint(
          painter: CodeGuidePainter(x: x, colour: skin!.pattern!),
          child: child,
        )
      : child;

  /// How wide the last row of [span] is when wrapped to [width].
  double _lastRow(BuildContext context, InlineSpan span, double width) {
    final painter = TextPainter(
      text: span,
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
      locale: _parts.locale,
    )..layout(maxWidth: math.max(0, width));
    final last = painter.computeLineMetrics().lastOrNull?.width ?? 0;
    painter.dispose();
    return last;
  }

  double _width(BuildContext context, InlineSpan span) {
    final painter = TextPainter(
      text: span,
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final width = painter.width;
    painter.dispose();
    return width;
  }
}
