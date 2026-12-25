import 'package:flutter/services.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../domain/playback_speed.dart';
import '../sleep_timer/sleep_timer_draft.dart' show asciiDigitsOf;
import 'sound_density.dart';
import 'sound_format.dart';

/// The speed in the heading: a small tonal field. A tap types in place (no
/// dialog), as the minutes of the sleep timer do.
///
/// Typing accepts "," and "." (other scripts' digits become ASCII), four
/// characters at most, and no "×". Enter, Done, or leaving the field sets the
/// number (snapped to 0.05 and kept in 0.5-2; empty or not a number keeps the
/// old speed). Esc and Back keep the old speed and only end the typing. With
/// a floating keyboard or split screen the inset stays 0, so hiding the
/// keyboard is not seen and does not end the typing.
/// While the field is [locked] it is plain text.
class SoundSpeedField extends StatefulWidget {
  const SoundSpeedField({
    super.key,
    required this.speed,
    required this.locked,
    required this.editing,
    required this.onEditingChanged,
    required this.onSet,
  });

  /// The speed to show (and to start typing from).
  final double speed;
  final bool locked;
  final bool editing;

  /// The field wants to start (true) or has ended (false) typing.
  final ValueChanged<bool> onEditingChanged;

  /// A typed number that means a speed.
  final ValueChanged<double> onSet;

  @override
  State<SoundSpeedField> createState() => SoundSpeedFieldState();
}

/// State of [SoundSpeedField]; the section asks it to set what is typed
/// before it acts on something else.
class SoundSpeedFieldState extends State<SoundSpeedField>
    with WidgetsBindingObserver {
  final _controller = TextEditingController();
  final _focus = FocusNode(debugLabel: 'SoundSpeedField');

  /// The typing is over (set or cancelled): the focus loss that follows an
  /// Enter or an Esc must not set the number a second time.
  bool _done = true;
  bool _hover = false;

  /// The on-screen keyboard has been up during this typing. Android's first
  /// Back only hides it and the app never sees the key: when it is gone again
  /// the typing ends with the old speed (Back keeps the old value).
  bool _keyboardSeen = false;

  /// The view's own bottom inset: the sheet may consume the one in
  /// `MediaQuery`.
  double get _inset => View.maybeOf(context)?.viewInsets.bottom ?? 0;

  @override
  void initState() {
    super.initState();
    _focus.addListener(_onFocus);
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeMetrics() {
    if (!mounted || !widget.editing || _done) return;
    final inset = _inset;
    if (inset > 0) {
      _keyboardSeen = true;
    } else if (_keyboardSeen) {
      // Only the arrival at 0 counts (the inset animates down).
      _keyboardSeen = false;
      _cancel();
    }
  }

  @override
  void didUpdateWidget(SoundSpeedField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.editing && !oldWidget.editing) _begin();
    if (!widget.editing && oldWidget.editing) {
      // Ended from outside (Back): the old speed stays.
      _done = true;
      if (_focus.hasFocus) _focus.unfocus();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _focus
      ..removeListener(_onFocus)
      ..dispose();
    _controller.dispose();
    super.dispose();
  }

  void _begin() {
    _done = false;
    _keyboardSeen = _inset > 0;
    final text = formatSpeedNumber(context, widget.speed);
    _controller.value = TextEditingValue(
      text: text,
      selection: TextSelection(baseOffset: 0, extentOffset: text.length),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.editing) _focus.requestFocus();
    });
  }

  void _onFocus() {
    if (_focus.hasFocus || !widget.editing) return;
    _finish(set: true);
  }

  /// Sets what is typed (when it means a speed) and ends the typing. Does
  /// nothing when nothing is being typed.
  void commit() => _finish(set: true);

  /// Ends the typing; [set] applies what was typed when it means a speed.
  void _finish({required bool set}) {
    if (_done) return;
    _done = true;
    final typed = double.tryParse(
      _asciiNumber(_controller.text).replaceAll(',', '.'),
    );
    widget.onEditingChanged(false);
    if (set && typed != null && typed.isFinite) {
      widget.onSet(PlaybackSpeed.snap(typed));
    }
  }

  /// Esc or Back: the old speed stays.
  void _cancel() {
    _done = true;
    widget.onEditingChanged(false);
    if (_focus.hasFocus) _focus.unfocus();
  }

  KeyEventResult _onKey(FocusNode _, KeyEvent event) {
    if (event is! KeyDownEvent ||
        event.logicalKey != LogicalKeyboardKey.escape ||
        !widget.editing) {
      return KeyEventResult.ignored;
    }
    // Esc closes the typing only; the next one closes the sheet.
    if (!KEscClaim.take(event)) return KeyEventResult.handled;
    _cancel();
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final density = SoundDensityScope.of(context);
    final style = density.speedFieldStyle(theme);
    final text = formatSpeed(context, widget.speed);
    // The same height (the touch area) and the same inner width in every
    // state, so the heading and the sheet never change size when typing
    // starts or the field locks.
    final inner = MediaQuery.textScalerOf(context)
        .scale(density.speedFieldInnerWidth);
    if (widget.locked) {
      return ConstrainedBox(
        constraints: BoxConstraints(minHeight: density.speedFieldHeight),
        child: Center(
          child: SizedBox(
            width: inner + _padding,
            child: Text(
              text,
              style: style,
              textAlign: TextAlign.end,
              maxLines: 1,
            ),
          ),
        ),
      );
    }
    final box = ConstrainedBox(
      constraints: BoxConstraints(minWidth: density.speedFieldMinWidth),
      child: DecoratedBox(
        decoration: ShapeDecoration(
          color: _hover && !widget.editing
              ? Color.alphaBlend(
                  scheme.onSurface.withValues(alpha: 0.08),
                  scheme.surfaceContainerHighest,
                )
              : scheme.surfaceContainerHighest,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(density.speedFieldRadius),
            side: widget.editing
                ? BorderSide(color: scheme.primary, width: 2)
                : BorderSide.none,
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          child: SizedBox(
            width: inner,
            child: widget.editing
                ? _editor(l10n, style)
                : Text(
                    text,
                    style: style,
                    textAlign: TextAlign.center,
                    maxLines: 1,
                  ),
          ),
        ),
      ),
    );
    if (widget.editing) {
      return Semantics(
        label: l10n.playbackSpeedField,
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: density.speedFieldHeight),
          child: Center(child: box),
        ),
      );
    }
    // One tap handler: the touch area around the visible field.
    return Semantics(
      button: true,
      label: l10n.playbackSpeedTapToType(text),
      child: MouseRegion(
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => widget.onEditingChanged(true),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: density.speedFieldHeight),
            child: Center(child: ExcludeSemantics(child: box)),
          ),
        ),
      ),
    );
  }

  /// The field's side padding (10 + 10), for the locked text to line up.
  static const double _padding = 20;

  Widget _editor(AppLocalizations l10n, TextStyle? style) {
    final scheme = Theme.of(context).colorScheme;
    return Focus(
      onKeyEvent: _onKey,
      // reuse-ok: raw-text-field: a centred number edited in place
      child: TextField(
        controller: _controller,
        focusNode: _focus,
        autofocus: true,
        textAlign: TextAlign.center,
        style: style,
        cursorColor: scheme.primary,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        textInputAction: TextInputAction.done,
        inputFormatters: [_SpeedTextFormatter()],
        decoration: const InputDecoration(
          isCollapsed: true,
          filled: false,
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
        ),
        onSubmitted: (_) => _finish(set: true),
        onTapOutside: (_) => _focus.unfocus(),
      ),
    );
  }
}

/// Keeps the text a number the field can read: ASCII digits and one "," or
/// "." at most, four characters at most. Text under an IME composition is
/// left alone until it ends.
class _SpeedTextFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    if (newValue.composing.isValid && !newValue.composing.isCollapsed) {
      return newValue;
    }
    var text = _asciiNumber(newValue.text);
    if (text.length > 4) text = text.substring(0, 4);
    if (text == newValue.text) return newValue;
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}

/// [raw] with other scripts' digits as ASCII, at most one "," or ".", and
/// every other character dropped.
String _asciiNumber(String raw) {
  final out = StringBuffer();
  var separators = 0;
  for (final ch in raw.runes.map(String.fromCharCode)) {
    if (ch == ',' || ch == '.') {
      if (separators++ == 0) out.write(ch);
    } else {
      out.write(asciiDigitsOf(ch));
    }
  }
  return out.toString();
}
