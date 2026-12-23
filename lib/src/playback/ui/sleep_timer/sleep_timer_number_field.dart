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

/// Keeps the last four digits typed and puts the colon before the last two, so
/// typing into a full field shifts the old digits out.
class SleepClockFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    if (_composing(newValue)) return newValue;
    var d = asciiDigitsOf(newValue.text);
    if (d.length > 4) d = d.substring(d.length - 4);
    final text = d.length > 2
        ? '${d.substring(0, d.length - 2)}:${d.substring(d.length - 2)}'
        : d;
    if (text == newValue.text) return newValue;
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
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
      ? parseTypedClock(raw)
      : parseTypedNumber(raw, widget.range!);
  FocusNode? _ownFocus;

  /// Last number reported to the parent that its rebuild has not delivered
  /// back through [SleepTimerNumberField.value] yet (submit and blur can
  /// arrive before that frame).
  int? _reported;
  FocusNode get _focus => widget.focusNode ?? (_ownFocus ??= FocusNode());

  @override
  void initState() {
    super.initState();
    _focus.addListener(_onFocusChanged);
  }

  @override
  void didUpdateWidget(SleepTimerNumberField old) {
    super.didUpdateWidget(old);
    _reported = null;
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
    final changed = old.value != widget.value && shown != widget.value;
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
    if (_controller.text == text) return;
    _controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }

  void _onFocusChanged() {
    if (!_focus.hasFocus) {
      _commitThenSettle();
    } else if (FormFactor.of(context) == FormFactor.desktop) {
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
    final typed = _parse(text);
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
      ),
    );
  }
}
