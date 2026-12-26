import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../playback/state/track_info_providers.dart';
import '../../state/lyric_portrait_provider.dart';
import '../../domain/lyric_speaker.dart';
import '../../domain/lyric_stanzas.dart';
import '../../../plugins/domain/package/lyrics_spec.dart';
import '../../domain/lyrics.dart';
import '../../state/reading/lyrics_reading_provider.dart';
import '../../state/reading/reading_prefs_provider.dart';
import '../../state/translation/translation_providers.dart';
import '../../state/translation/translation_view.dart';
import '../lyric_sweep.dart';
import '../reading/reading_text_styles.dart' show toKRubySpans;
import '../translation/line_translation.dart';
import 'dialog_art.dart';
import 'dialog_box.dart';
import 'dialog_look.dart';
import 'dialog_skin_art.dart';
import 'lyrics_style_look.dart';

/// Finds the button of the log, the column of the lines just sung and the row
/// of the next one.
const Key dialogLogButtonKey = ValueKey('dialog-log-button');
const Key dialogColumnKey = ValueKey('dialog-column');
const Key dialogNextKey = ValueKey('dialog-next');

/// Room above the log and the column, for the button.
const double _top = 56;

/// The log button, and how far it stands below the top of the area.
const Size _buttonSize = Size(97, 40);
const double _buttonTop = 10;

/// Room a phone held sideways keeps beside them, for the button.
const double _lowSide = 148;

/// From this text scale on the picture is small.
const double _bigText = 1.6;

/// Most lines of the column, the oldest of them fainter.
const int _columnLines = 3;

/// The area of the dialog style, from the back: the cover as a scene, a veil
/// for the log, the log (the view's own list), the lines just sung, the box and
/// the next line.
class DialogStage extends ConsumerStatefulWidget {
  const DialogStage({
    super.key,
    required this.look,
    required this.stage,
    required this.list,
  });

  final DialogLyricsLook look;
  final LyricsStage stage;
  final Widget Function(double height) list;

  @override
  ConsumerState<DialogStage> createState() => _DialogStageState();
}

class _DialogStageState extends ConsumerState<DialogStage> {
  final _button = FocusNode(debugLabel: 'dialog log');

  /// The measure of the box, kept while nothing it is made from changes.
  (Object?, DialogFit)? _fit;

  /// What [_height] was taken for, readings aside.
  Object? _room;

  /// The height of the box, held while the log is open: the list must not move
  /// under a finger.
  double? _height;

  /// The finger on the column, passed to the list.
  Drag? _drag;

  /// The button has focus only so that Esc is heard, and what had it before.
  bool _tookFocus = false;
  FocusNode? _before;

  /// The log, made once for a height: a new line must not build it again.
  (double, Widget)? _list;

  LyricsStage get _stage => widget.stage;

  @override
  void initState() {
    super.initState();
    _stage.paused.addListener(_onOpen);
  }

  @override
  void didUpdateWidget(DialogStage old) {
    super.didUpdateWidget(old);
    _list = null;
    if (old.stage.paused != _stage.paused) {
      old.stage.paused.removeListener(_onOpen);
      _stage.paused.addListener(_onOpen);
    }
  }

  @override
  void dispose() {
    _stage.paused.removeListener(_onOpen);
    _button.dispose();
    super.dispose();
  }

  /// Esc reaches the stage only from a node inside it. Focus taken for that
  /// is given back when the log closes, and never taken from a text field.
  void _onOpen() {
    if (!_stage.paused.value) {
      if (_tookFocus && _button.hasPrimaryFocus) {
        // Its own scope forgets a node of another one.
        final before = _before;
        if (before != null &&
            before is! FocusScopeNode &&
            before.context != null) {
          before.requestFocus();
        } else {
          _button.unfocus(
            disposition: UnfocusDisposition.previouslyFocusedChild,
          );
        }
      }
      _tookFocus = false;
      _before = null;
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_stage.paused.value || textInputFocused()) return;
      if (_button.hasPrimaryFocus) return;
      _tookFocus = true;
      _before = FocusManager.instance.primaryFocus;
      _button.requestFocus();
    });
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent ||
        event.logicalKey != LogicalKeyboardKey.escape ||
        !_stage.paused.value ||
        !KEscClaim.take(event)) {
      return KeyEventResult.ignored;
    }
    _stage.backToLine();
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) => FocusTraversalGroup(
    // Tab goes through the stage before what stands beside it.
    child: Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: _onKey,
      child: _area(),
    ),
  );

  Widget _area() => ValueListenableBuilder<bool>(
    valueListenable: _stage.paused,
    builder: (context, open, _) => PopScope(
      // Not PageLayerScope: it leaves Esc to any route the root navigator
      // can still close, and the lyrics screen is one.
      canPop: !(open && TickerMode.valuesOf(context).enabled),
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _stage.backToLine();
      },
      child: KAreaBuilder(
        builder: (context, area) => ValueListenableBuilder<int>(
          valueListenable: _stage.activeLine,
          builder: (context, active, _) => _layers(context, area, active, open),
        ),
      ),
    ),
  );

  Widget _layers(BuildContext context, Size area, int active, bool open) {
    final stage = _stage;
    final look = widget.look;
    final lines = stage.lyrics.lines;
    final scheme = Theme.of(context).colorScheme;
    final scaler = MediaQuery.textScalerOf(context);
    final low = isLowLandscape(context);
    final big = scaler.scale(10) >= 10 * _bigText;
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : KMotion.lineFade;
    final boxWidth = math.max(
      0.0,
      math.min(area.width - 2 * KSpace.x2, dialogMaxWidth),
    );
    final drawing = look.drawing;
    var portrait = drawing.spec.portrait;
    final textSize = dialogTextSize(stage.size) * drawing.type.scale;
    final shown = look.shown(active);

    final trackId = stage.trackId;
    final info = trackId == null
        ? null
        : ref.watch(trackInfoProvider(trackId)).value;
    // Only a picture of the singer stands behind the box; a cover faded at its
    // edge would be a blur, so it goes in a round ring above the frame.
    if (portrait.place == DialogPlace.stand &&
        trackId != null &&
        ref.watch(
          lyricPortraitProvider(trackId)
              .select((p) => !p.searching && p.artist == null),
        )) {
      portrait = (
        place: DialogPlace.above,
        shape: DialogShape.round,
        cells: portrait.cells,
        duotone: portrait.duotone,
        hard: portrait.hard,
      );
    }
    // A small picture above the frame stands in for the rest with large text.
    final stands = !big && portrait.place == DialogPlace.stand;
    final inside = !big && portrait.place == DialogPlace.inside;
    final face = DialogFace(
      name:
          stage.sample?.speaker ??
          lyricSpeaker(
            title: info?.title ?? '',
            artist: info?.artist,
            artists: info?.artists ?? const [],
          ),
      picture: trackId == null || stands
          ? null
          : (side) => DialogPortrait(
              trackId: trackId,
              side: side,
              height: !big && !inside && portrait.shape == DialogShape.arch
                  ? side + 12
                  : side,
              spec: portrait,
              corner: drawing.corner,
            ),
      inside: inside,
      shape: portrait.shape,
      insideSide: 72,
    );
    final chrome = dialogChrome(context, face, drawing.spec.frame);
    final textWidth = math.max(1.0, boxWidth - chrome.width);
    final rise = face.rise(big: big, scaler: scaler);
    final nextHeight = math.max(
      32.0,
      scaler.scale(13 * drawing.type.scale) * 1.4 + 14,
    );
    final boxBottom = nextHeight + KSpace.x4;

    final layout = stage.layout;
    final view = layout == null || trackId == null
        ? null
        : ref.watch(trackTranslationProvider(trackId));
    // The sample song of a preview brings its own translation.
    final made = stage.sample?.translation;
    // In place of the words, a translation leaves the original a small row.
    final translated = layout != null || made != null;

    final room = (
      textWidth,
      textSize,
      scaler,
      area.height,
      translated,
      stage.readingSize,
      MediaQuery.boldTextOf(context),
      rise,
    );
    // Readings that arrive do not move the box under an open log.
    if (_room != room) {
      _room = room;
      _height = null;
    }
    final expects = _expectsReading();
    final key = (room, stage.readings, expects);
    if (_fit?.$1 != key) {
      _fit = (
        key,
        dialogFit(
          context,
          lines: lines,
          line: (i) => _said(
            i,
            null,
          ).rubyText(_words(context, textSize), stage.readingSize.lineScale),
          reading: (i) {
            final reading = stage.reading(i);
            return reading != null && reading.hasText ? reading.text : null;
          },
          ruby: (i) => stage.reading(i)?.hasRuby ?? false,
          translated: translated,
          subScale: drawing.subScale,
          minReadingRows: expects ? 1 : 0,
          width: textWidth,
          maxHeight: math.max(
            0,
            area.height * (low ? .7 : .56) - chrome.height - rise,
          ),
        ),
      );
    }
    final fit = _fit!.$2;

    final of = shown < 0 || lines[shown].isGap
        ? (text: null, pending: false)
        : made != null
        ? (text: made(shown), pending: false)
        : view == null
        ? (text: null, pending: false)
        : lineTranslationOf(lines[shown], view);
    final said = _said(
      shown,
      of.text == null
          ? null
          : LineTranslation(
              text: of.text,
              replace: layout?.replace ?? false,
              rtl: layout?.rtl ?? false,
            ),
    );

    // Without word times nobody knows when to turn a page: the box grows for
    // the whole line at once.
    var height = fit.height;
    int? paged;
    if (shown >= 0 && said.gap == null) {
      final rows = dialogRows(
        context,
        said.rubyText(_words(context, textSize), stage.readingSize.lineScale),
        width: textWidth,
      );
      if (said.words.isNotEmpty) {
        if (rows.rows > fit.rows) paged = shown;
      } else if (rows.rows > fit.rows) {
        final natural = fit.height + (rows.rows - fit.rows) * rows.row;
        height = math.max(
          fit.height,
          math.min(natural, area.height * .74 - chrome.height - rise),
        );
      }
    }
    height = math.max(height, face.leastHeight);
    if (open) {
      height = _height ??= height;
    } else {
      _height = height;
    }
    if (paged != look.pagedLine) {
      look.pagedLine = paged;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _stage.rewatch();
      });
    }

    final boxHeight = rise + chrome.height + height;
    final listTop = low ? 0.0 : _top;
    final listBottom = boxBottom + boxHeight + KSpace.x2;
    final listHeight = math.max(0.0, area.height - listTop - listBottom);
    final side = (area.width - boxWidth) / 2 + KSpace.x1;
    final listRight = low ? _lowSide : 0.0;
    stage.onHeight(listHeight);
    if (_list?.$1 != listHeight) _list = (listHeight, widget.list(listHeight));

    final line = shown >= 0 ? lines[shown] : const LyricLine(Duration.zero, '');
    final l10n = AppLocalizations.of(context);
    final words = [?said.above, said.text, ?said.translation].join(', ');

    Widget faded({required bool visible, required Widget child}) =>
        AnimatedOpacity(
          opacity: visible ? 1 : 0,
          duration: duration,
          child: child,
        );

    return Stack(
      children: [
        Positioned.fill(
          child: ExcludeSemantics(
            child: drawing.spec.scene.isEmpty
                ? DialogScene(art: stage.art, wide: stage.wideScene)
                : DialogSkinScene(
                    layers: drawing.spec.scene,
                    clock: stage.clock,
                    frozen: open,
                  ),
          ),
        ),
        Positioned.fill(
          child: IgnorePointer(
            child: AnimatedOpacity(
              opacity: open ? .94 : 0,
              duration: duration,
              child: ColoredBox(color: scheme.surface),
            ),
          ),
        ),
        // Behind the words, its foot under the frame.
        if (stands && trackId != null)
          Positioned(
            right: (area.width - boxWidth) / 2 - 6,
            bottom: boxBottom + chrome.height + height - 22,
            child: IgnorePointer(
              child: faded(
                visible: !open,
                child: DialogPortrait(
                  trackId: trackId,
                  side: low ? 160 : 210,
                  height: low ? 176 : 236,
                  spec: portrait,
                  stands: true,
                ),
              ),
            ),
          ),
        Positioned(
          top: listTop,
          bottom: listBottom,
          left: 0,
          right: listRight,
          child: faded(visible: open, child: _list!.$2),
        ),
        // Stays in the tree while the log is open: a drag that began on it is
        // still being passed on.
        Positioned(
          key: dialogColumnKey,
          top: listTop,
          bottom: listBottom,
          left: side,
          // Room for who stands at the right.
          right: math.max(stands ? boxWidth * .36 : side, listRight),
          child: IgnorePointer(
            ignoring: open,
            child: ExcludeSemantics(
              excluding: open,
              child: faded(
                visible: !open,
                child: _column(
                  context,
                  shown: shown,
                  width: math.max(
                    0,
                    area.width -
                        side -
                        math.max(stands ? boxWidth * .36 : side, listRight),
                  ),
                  height: listHeight,
                  view: view,
                ),
              ),
            ),
          ),
        ),
        Positioned(
          // The target is 4 dp taller than the button on each side.
          top: _buttonTop - 4,
          right: math.max(
            math.max(KSpace.x3, (area.width - boxWidth) / 2),
            stage.sample?.endCorner ?? 0,
          ),
          child: _logButton(l10n, open),
        ),
        Positioned(
          bottom: boxBottom,
          left: (area.width - boxWidth) / 2,
          width: boxWidth,
          child: DialogBox(
            said: said,
            fit: fit,
            face: face,
            // A picture inside the frame is part of it; one above it would
            // stand in the log.
            showPicture: !open || inside,
            height: height,
            width: textWidth,
            size: textSize,
            position: stage.clock,
            line: line,
            running: shown == active,
            big: big,
            readingScale: stage.readingSize.lineScale,
            drawing: drawing,
            playing: stage.sample?.playing,
            pending: of.pending,
            onTap: shown < 0 || line.isGap
                ? null
                : () => stage.seekToLine(shown),
            label: l10n.lyricsDialogBoxLabel(face.name, words),
          ),
        ),
        Positioned(
          bottom: KSpace.x2,
          left: (area.width - boxWidth) / 2 + KSpace.x1,
          width: math.max(0, boxWidth - KSpace.x2),
          height: nextHeight,
          child: _next(context, shown, view),
        ),
      ],
    );
  }

  /// One widget in both states, so it keeps the focus it has.
  Widget _logButton(AppLocalizations l10n, bool open) {
    const style = ButtonStyle(
      minimumSize: WidgetStatePropertyAll(_buttonSize),
      // The sizes above on a desktop too.
      visualDensity: VisualDensity.standard,
      tapTargetSize: MaterialTapTargetSize.padded,
    );
    if (open) {
      return FilledButton(
        key: dialogLogButtonKey,
        focusNode: _button,
        style: style,
        onPressed: _stage.backToLine,
        child: Text(l10n.lyricsDialogBack),
      );
    }
    return FilledButton.tonal(
      key: dialogLogButtonKey,
      focusNode: _button,
      style: style.copyWith(
        padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(horizontal: 11),
        ),
      ),
      onPressed: _stage.takeOver,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: KSpace.x2,
        children: [
          const Icon(Icons.notes, size: 18),
          Text(l10n.lyricsDialogLog),
        ],
      ),
    );
  }

  TextStyle _words(BuildContext context, double size) => dialogTextStyle(
    context,
    size,
    _stage.locale,
    weight: widget.look.drawing.type.weight,
    height: widget.look.drawing.type.height,
  );

  /// A line of reading is set to show: its row is kept before it arrives.
  bool _expectsReading() {
    final id = _stage.trackId;
    final lang = ref.watch(
      lyricsReadingLangProvider((trackId: id, lyrics: _stage.lyrics)),
    );
    if (lang == null) return false;
    final prefs = id == null
        ? ref.watch(globalReadingPrefsProvider)
        : ref.watch(readingPrefsProvider((id, lang.bcp47))).value;
    return prefs?.showsText(lang) ?? false;
  }

  /// What the box says for line [index], -1 being before the first.
  DialogSaid _said(int index, LineTranslation? translation) {
    final lines = _stage.lyrics.lines;
    if (index < 0) {
      final intro =
          lines.isNotEmpty &&
          lyricGapShown(
            const [LyricLine(Duration.zero, '')],
            [lines.first.time],
            0,
          );
      return DialogSaid(
        text: '',
        gap: intro ? (start: Duration.zero, end: lines.first.time) : null,
      );
    }
    final line = lines[index];
    if (line.isGap) {
      final end = widget.look.ends[index];
      return DialogSaid(
        text: '',
        gap: end == null ? null : (start: line.time, end: end),
      );
    }
    final reading = _stage.reading(index);
    final original = reading?.shownText(line.text) ?? line.text;
    final readingText = reading != null && reading.hasText
        ? reading.text
        : null;
    final translated = translation?.text;
    if (translated != null && translation!.replace) {
      return DialogSaid(
        text: translated,
        above: original,
        reading: readingText,
        locale: _stage.locale,
      );
    }
    return DialogSaid(
      text: original,
      ruby: reading != null && reading.hasRuby
          ? toKRubySpans(reading.ruby)
          : const [],
      words: lyricShownWords(line.words, line.text, original),
      reading: readingText,
      translation: translated,
      rtl: translation?.rtl ?? false,
      locale: _stage.locale,
    );
  }

  /// Line [index] as the column and the next row show it.
  String _text(int index, TranslationView? view) {
    final line = _stage.lyrics.lines[index];
    if (view != null && (_stage.layout?.replace ?? false)) {
      final text = lineTranslationOf(line, view).text;
      if (text != null) return text;
    }
    return _stage.reading(index)?.shownText(line.text) ?? line.text;
  }

  /// The lines just sung, the newest at the foot; the oldest are left out when
  /// short of room.
  Widget _column(
    BuildContext context, {
    required int shown,
    required double width,
    required double height,
    required TranslationView? view,
  }) {
    final lines = _stage.lyrics.lines;
    final scheme = Theme.of(context).colorScheme;
    final drawing = widget.look.drawing;
    final style = dialogTextStyle(
      context,
      15 * drawing.type.scale,
      _stage.locale,
      weight: drawing.rowWeight,
    );
    final scaler = MediaQuery.textScalerOf(context);
    final rows = <Widget>[];
    var left = height;
    var taken = 0;
    for (var i = shown - 1; i >= 0 && taken < _columnLines; i--) {
      if (lines[i].isGap) continue;
      final text = _text(i, view);
      final painter = TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: lyricDirectionOf(text) ?? TextDirection.ltr,
        textScaler: scaler,
        maxLines: 2,
      )..layout(maxWidth: math.max(1, width - 2 * KSpace.x3));
      final rowHeight = math.max(44.0, painter.height + 2 * KSpace.x2);
      painter.dispose();
      left -= rowHeight + KSpace.x1 + 2;
      if (left < 0) break;
      final index = i;
      Widget row = Material(
        color: scheme.surface.withValues(alpha: drawing.rowAlpha(scheme)),
        borderRadius: widget.look.drawing.corner ?? KRadius.sm,
        child: InkWell(
          borderRadius: widget.look.drawing.corner ?? KRadius.sm,
          // The log button is the way in from the keyboard.
          canRequestFocus: false,
          onTap: () => _stage.seekToLine(index),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: KSpace.x3,
                vertical: KSpace.x2,
              ),
              child: Text(
                text,
                style: style,
                textDirection: lyricDirectionOf(text),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
        ),
      );
      // A row drawn solid has no contrast to spare for a fade.
      if (taken == _columnLines - 1 && drawing.rowAlpha(scheme) < 1) {
        row = Opacity(
          opacity: widget.look.drawing.oldestRow(scheme),
          child: row,
        );
      }
      // At the side its words start from, as in the box.
      rows.insert(0, Align(alignment: _side(text), child: _passedOn(row)));
      taken++;
    }
    return Column(
      mainAxisAlignment: MainAxisAlignment.end,
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: KSpace.x1 + 2,
      children: rows,
    );
  }

  /// A drag or a wheel on a row of the column scrolls the log under it.
  Widget _passedOn(Widget row) {
    // A trackpad pan is a drag of the detector below, flung like any other.
    return Listener(
      onPointerSignal: (event) {
        final scroll = _stage.scroll;
        if (event is! PointerScrollEvent || !scroll.hasClients) return;
        _stage.onPointerInput(event);
        scroll.position.pointerScroll(event.scrollDelta.dy);
      },
      child: GestureDetector(
        // The list moves as far as the finger, the slop included.
        dragStartBehavior: DragStartBehavior.down,
        onVerticalDragStart: (details) {
          final scroll = _stage.scroll;
          if (!scroll.hasClients) return;
          _drag = scroll.position.drag(details, () => _drag = null);
        },
        onVerticalDragUpdate: (details) => _drag?.update(details),
        onVerticalDragEnd: (details) => _drag?.end(details),
        onVerticalDragCancel: () => _drag?.cancel(),
        child: row,
      ),
    );
  }

  Widget _next(BuildContext context, int shown, TranslationView? view) {
    final lines = _stage.lyrics.lines;
    final scheme = Theme.of(context).colorScheme;
    final l10n = AppLocalizations.of(context);
    var next = shown + 1;
    while (next < lines.length &&
        lines[next].isGap &&
        !lyricGapShown(lines, widget.look.ends, next)) {
      next++;
    }
    final drawing = widget.look.drawing;
    final style = dialogSubStyle(context).copyWith(
      fontSize: 13 * drawing.type.scale,
      fontWeight: drawing.skin == null ? null : drawing.type.weight,
      color: scheme.onSurface,
    );
    final String? label;
    final String text;
    if (next >= lines.length) {
      label = null;
      text = l10n.lyricsDialogEnd;
    } else {
      label = l10n.lyricsDialogNext;
      final end = widget.look.ends[next];
      text = !lines[next].isGap
          ? _text(next, view)
          : '• • •  ${l10n.lyricsChatGapLeft(((end! - lines[next].time).inMilliseconds / 1000).ceil())}';
    }
    final index = next;
    return Material(
      key: dialogNextKey,
      color: scheme.surface.withValues(alpha: drawing.rowAlpha(scheme)),
      borderRadius: widget.look.drawing.corner ?? KRadius.sm,
      child: InkWell(
        borderRadius: widget.look.drawing.corner ?? KRadius.sm,
        onTap: label == null ? null : () => _stage.seekToLine(index),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: KSpace.x3),
          child: Align(
            alignment: _side(text),
            child: Text.rich(
              TextSpan(
                style: style,
                children: [
                  if (label != null)
                    TextSpan(
                      text: '$label  ',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  TextSpan(text: text),
                ],
              ),
              textDirection: lyricDirectionOf(text),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ),
      ),
    );
  }

  static Alignment _side(String text) =>
      lyricDirectionOf(text) == TextDirection.rtl
      ? Alignment.centerRight
      : Alignment.centerLeft;
}
