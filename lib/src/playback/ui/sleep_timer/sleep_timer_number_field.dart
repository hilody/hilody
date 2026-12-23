import 'package:flutter/services.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../foundation/format/time_of_day_text.dart';
import 'sleep_timer_draft.dart';

/// Keeps what is typed or pasted a clean number: other scripts' digits become
/// ASCII, every other character goes, and the whole number is clamped before
/// it is shown ("1000" → "720"). Empty and zero show as typed (they are not a
/// value; the field puts the last valid number back when it is left).
/// Text under an IME composition is left alone until the composition ends.
class SleepNumberFormatter extends TextInputFormatter {
  SleepNumberFormatter(this.range);

  final SleepTimerRange range;

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    if (_composing(newValue)) return newValue;
    final result = _clean(newValue.text);
    return result.text == newValue.text ? newValue : result;
  }

  TextEditingValue _clean(String raw) {
    final typed = parseTypedNumber(raw, range);
    final text = typed != null
        ? '$typed'
        : (asciiDigitsOf(raw).isEmpty ? '' : '0');
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}

/// The clock time [raw] means, as a minute of the day, or null: three or four
/// digits, hours then minutes, both possible on a 24 hour clock.
int? parseTypedClock(String raw) {
  final digits = asciiDigitsOf(raw);
  if (digits.length < 3 || digits.length > 4) return null;
  final hour = int.parse(digits.substring(0, digits.length - 2));
  final minute = int.parse(digits.substring(digits.length - 2));
  return hour < 24 && minute < 60 ? hour * 60 + minute : null;
}

/// "23:30" for minute 1410 of the day.
String formatClockMinute(int minute) =>
    timeOfDayText(DateTime(2000, 1, 1, minute ~/ 60, minute % 60));

/// Puts the colon before the last two digits and keeps the caret beside the same
/// digits. A full field is typed over from the caret on, and past its end the
/// first digits shift out: four digits typed are the time, wherever the caret
/// was. Of a longer paste the last four digits stay.
class SleepClockFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    if (_composing(newValue)) return newValue;
    var d = asciiDigitsOf(oldValue.text);
    final int caret;
    final inserted = _insertedAtCaret(oldValue, newValue);
    if (d.length == 4 && inserted != null) {
      var at = asciiDigitsOf(
        oldValue.text.substring(0, oldValue.selection.start),
      ).length;
      for (final c in asciiDigitsOf(inserted).split('')) {
        if (at < 4) {
          d = d.replaceRange(at, at + 1, c);
          at++;
        } else {
          d = d.substring(1) + c;
        }
      }
      caret = at;
    } else {
      d = asciiDigitsOf(newValue.text);
      final sel = newValue.selection;
      final after = sel.isValid
          ? asciiDigitsOf(newValue.text.substring(sel.end)).length
          : 0;
      if (d.length > 4) d = d.substring(d.length - 4);
      caret = after > d.length ? 0 : d.length - after;
    }
    final hours = d.length - 2;
    final text = hours > 0
        ? '${d.substring(0, hours)}:${d.substring(hours)}'
        : d;
    if (text == newValue.text) return newValue;
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(
        offset: hours > 0 && caret > hours ? caret + 1 : caret,
      ),
    );
  }

  /// What was typed or pasted at a plain caret, null for any other edit.
  static String? _insertedAtCaret(TextEditingValue old, TextEditingValue now) {
    final sel = old.selection;
    if (!sel.isValid || !sel.isCollapsed) return null;
    final end = now.text.length - (old.text.length - sel.end);
    if (end <= sel.start ||
        !now.text.startsWith(old.text.substring(0, sel.start)) ||
        !now.text.endsWith(old.text.substring(sel.end))) {
      return null;
    }
    return now.text.substring(sel.start, end);
  }
}

bool _composing(TextEditingValue v) =>
    v.composing.isValid && !v.composing.isCollapsed;

/// The big number of the custom screen, which can be typed over.
///
/// [value] is the last valid number: a typed number reaches [onChanged] as
/// soon as it means a value; empty and zero do not. Leaving the field shows
/// [value] again. Enter / Done does the same and calls [onSubmit], so an empty
/// field submits the last valid number. On desktop focusing selects the whole
/// number; on touch shells it is a plain text field (the platform places the
/// caret, what is typed stays). The field never takes focus by itself (the modal decides, and
/// never on mobile, where the keyboard would cover the sheet).
class SleepTimerNumberField extends StatefulWidget {
  const SleepTimerNumberField({
    super.key,
    required this.value,
    required SleepTimerRange this.range,
    required this.semanticsLabel,
    required this.onChanged,
    required this.onSubmit,
    this.focusNode,
  });

  /// The clock time field: [value] is a minute of the day, shown as "HH:MM".
  const SleepTimerNumberField.clock({
    super.key,
    required this.value,
    required this.semanticsLabel,
    required this.onChanged,
    required this.onSubmit,
    this.focusNode,
  }) : range = null;

  final int value;

  /// Null for the clock time field.
  final SleepTimerRange? range;

  /// Screen reader name ("Số phút" / "Số bài" / "Giờ tắt").
  final String semanticsLabel;
  final ValueChanged<int> onChanged;
  final VoidCallback onSubmit;

  /// Lets the modal move focus here; the field makes its own when null.
  final FocusNode? focusNode;

  @override
  State<SleepTimerNumberField> createState() => _SleepTimerNumberFieldState();
}

class _SleepTimerNumberFieldState extends State<SleepTimerNumberField> {
  late final TextEditingController _controller = TextEditingController(
    text: _format(widget.value),
  );

  String _format(int value) =>
      widget.range == null ? formatClockMinute(value) : '$value';

  int? _parse(String raw) => widget.range == null
      ? (_cut ? null : parseTypedClock(raw))
      : parseTypedNumber(raw, widget.range!);
  FocusNode? _ownFocus;

  /// The text field keeps its state (and the keyboard) between the number and
  /// the clock layout.
  final _fieldKey = GlobalKey();

  /// Clock field: the time before the typing began. It is the value again while
  /// the text is no time; one passed on the way ("240" of "2400") is not what
  /// the user meant.
  late int _before;

  /// Clock field: the digits last seen, and whether they are what a deletion
  /// left of a whole time ("2:33" of "23:30"), which is not a time.
  late String _digits;
  bool _cut = false;

  /// Last number reported to the parent that its rebuild has not delivered
  /// back through [SleepTimerNumberField.value] yet (submit and blur can
  /// arrive before that frame).
  int? _reported;
  FocusNode get _focus => widget.focusNode ?? (_ownFocus ??= FocusNode());

  @override
  void initState() {
    super.initState();
    _before = widget.value;
    _digits = asciiDigitsOf(_controller.text);
    _focus.addListener(_onFocusChanged);
  }

  @override
  void didUpdateWidget(SleepTimerNumberField old) {
    super.didUpdateWidget(old);
    // The field's own report coming back: the text is still being typed.
    final own = _reported == widget.value;
    _reported = null;
    if (!own && old.value != widget.value) _before = widget.value;
    if (old.focusNode != widget.focusNode) {
      (old.focusNode ?? _ownFocus)?.removeListener(_onFocusChanged);
      _focus.addListener(_onFocusChanged);
    }
    // The number came from a button, the ruler, a chip or another kind: show
    // it unless the text already means it (typing keeps the caret) or the
    // user is composing.
    final value = _controller.value;
    if (_composing(value)) return;
    final shown = _parse(value.text);
    final changed = !own && old.value != widget.value && shown != widget.value;
    if (old.range != widget.range || changed) {
      _settle();
    }
  }

  @override
  void dispose() {
    _focus.removeListener(_onFocusChanged);
    _ownFocus?.dispose();
    _controller.dispose();
    super.dispose();
  }

  /// Shows [SleepTimerNumberField.value] again.
  void _settle() {
    final text = _format(_reported ?? widget.value);
    _cut = false;
    _digits = asciiDigitsOf(text);
    if (_controller.text == text) return;
    _controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }

  void _onFocusChanged() {
    if (!_focus.hasFocus) {
      _commitThenSettle();
      return;
    }
    _before = _reported ?? widget.value;
    if (FormFactor.of(context) == FormFactor.desktop) {
      // Spec: the number is selected whole when the desktop modal opens.
      _selectAll();
    }
  }

  /// Digits still under an IME composing region were not reported while
  /// typing: when the field is left or submitted they count. A valid number
  /// the parent does not know yet is reported and shown; otherwise the last
  /// valid number comes back.
  void _commitThenSettle() {
    final typed = _parse(_controller.text);
    if (typed != null && typed != (_reported ?? widget.value)) {
      _reported = typed;
      widget.onChanged(typed);
      final text = _format(typed);
      _digits = asciiDigitsOf(text);
      _controller.value = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      );
      return;
    }
    _settle();
  }

  void _selectAll() {
    _controller.value = _controller.value.copyWith(
      selection: TextSelection(
        baseOffset: 0,
        extentOffset: _controller.text.length,
      ),
      composing: TextRange.empty,
    );
  }

  void _onEdited(String text) {
    if (_composing(_controller.value)) return;
    if (widget.range == null) {
      final digits = asciiDigitsOf(text);
      _cut =
          digits.length == 3 &&
          (digits == _digits && _cut ||
              _digits.length == 4 &&
                  [
                    for (var i = 0; i < 4; i++)
                      _digits.replaceRange(i, i + 1, ''),
                  ].contains(digits));
      _digits = digits;
    }
    final typed = _parse(text) ?? (widget.range == null ? _before : null);
    if (typed == null) return;
    _reported = typed;
    widget.onChanged(typed);
  }

  void _onSubmitted(String _) {
    _commitThenSettle();
    widget.onSubmit();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final desktop = FormFactor.of(context) == FormFactor.desktop;
    final base = desktop
        ? theme.textTheme.displayMedium
        : theme.textTheme.displayLarge;
    if (widget.range != null) return _field(context, base);
    // "23:30" is wider than the room between the step buttons on a narrow
    // screen with large text: the clock field keeps its own width and scales
    // down to fit.
    final painter = TextPainter(
      text: TextSpan(text: '00:00', style: base),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    final width = painter.width + KSpace.x4;
    painter.dispose();
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: SizedBox(width: width, child: _field(context, base)),
    );
  }

  Widget _field(BuildContext context, TextStyle? base) {
    final scheme = Theme.of(context).colorScheme;
    final desktop = FormFactor.of(context) == FormFactor.desktop;
    return Semantics(
      label: widget.semanticsLabel,
      child: TextField(
        key: _fieldKey,
        controller: _controller,
        focusNode: _focus,
        textAlign: TextAlign.center,
        keyboardType: TextInputType.number,
        textInputAction: TextInputAction.done,
        inputFormatters: [
          widget.range == null
              ? SleepClockFormatter()
              : SleepNumberFormatter(widget.range!),
        ],
        style: base?.copyWith(
          color: scheme.onSurface,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
        cursorColor: scheme.primary,
        // Touch shells: the caret is as tall as the (scaled) digits, not the
        // whole line box, and the field keeps a little air above and below
        // it. Desktop keeps the default caret and the compact field.
        cursorHeight: desktop || base?.fontSize == null
            ? null
            : MediaQuery.textScalerOf(context).scale(base!.fontSize!),
        decoration: InputDecoration(
          isCollapsed: true,
          contentPadding: desktop
              ? EdgeInsets.zero
              : const EdgeInsets.symmetric(vertical: KSpace.x1),
          filled: false,
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: UnderlineInputBorder(
            borderSide: BorderSide(color: scheme.primary),
          ),
        ),
        onChanged: _onEdited,
        onSubmitted: _onSubmitted,
        // Desktop: a refused Enter keeps the keyboard focus in the field.
        onEditingComplete: desktop ? _controller.clearComposing : null,
      ),
    );
  }
}
