import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../tokens/k_font.dart';
import '../../tokens/k_shape.dart';
import '../../tokens/k_space.dart';

/// `RRGGBB` (with or without `#`, any case, outer spaces ignored) as an opaque
/// colour; null for anything else. Eight digits (`RRGGBBAA`) are read too and
/// the alpha byte is dropped, as colours here are opaque.
Color? parseHexColorCode(String text) {
  final t = text.trim();
  final digits = t.startsWith('#') ? t.substring(1) : t;
  if (!RegExp(r'^[0-9a-fA-F]{6}([0-9a-fA-F]{2})?$').hasMatch(digits)) {
    return null;
  }
  return Color(0xFF000000 | int.parse(digits.substring(0, 6), radix: 16));
}

/// `#RRGGBB` of [c], upper case (alpha dropped). The one format of colour
/// codes inside hilody_ui.
String hexCodeOf(Color c) =>
    '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';

String _digitsOf(Color c) => hexCodeOf(c).substring(1);

final _nonHex = RegExp('[^0-9a-fA-F]');

/// Keeps hex digits only, upper case, at most 6, and the caret where the user
/// put it. When the code is full, an insert that adds fewer than 6 digits is
/// refused; one that adds 6 or more (a paste) replaces the code with its first
/// 6 digits, so a pasted `#RRGGBBAA` loses its alpha.
final _hexDigitsFormatter = TextInputFormatter.withFunction((old, now) {
  final raw = now.text.replaceAll(_nonHex, '').toUpperCase();
  if (raw.length <= 6) {
    final caret = now.selection.baseOffset.clamp(0, now.text.length);
    final before = now.text.substring(0, caret).replaceAll(_nonHex, '').length;
    return TextEditingValue(
      text: raw,
      selection: TextSelection.collapsed(offset: before),
    );
  }
  // Over 6 digits: what was inserted decides (common prefix / suffix diff).
  final o = old.text;
  final n = now.text;
  var p = 0;
  while (p < o.length && p < n.length && o[p] == n[p]) {
    p++;
  }
  var q = 0;
  while (q < o.length - p &&
      q < n.length - p &&
      o[o.length - 1 - q] == n[n.length - 1 - q]) {
    q++;
  }
  final inserted = n
      .substring(p, n.length - q)
      .replaceAll(_nonHex, '')
      .toUpperCase();
  if (inserted.length < 6) return old;
  final cut = inserted.substring(0, 6);
  return TextEditingValue(
    text: cut,
    selection: TextSelection.collapsed(offset: 6),
  );
});

/// The code field of the colour dialog: "{label} #RRGGBB" with a dot of the
/// colour at the end.
///
/// Typing is filtered to 0-9 A-F (6 digits). A full code goes to [onChanged]
/// at once; a shorter one changes nothing outside: the border turns `error`
/// and [incompleteMessage] shows under it. Enter on a full code runs
/// [onSubmitted]. A new [value] from outside (the wheel, a tile) rewrites the
/// text and clears the error.
///
/// The field turns off autocorrect and suggestions and asks for a
/// visible-password keyboard, so a Telex input method cannot rewrite letters.
class KHexColorField extends StatefulWidget {
  const KHexColorField({
    super.key,
    required this.value,
    required this.dot,
    required this.onChanged,
    required this.onSubmitted,
    required this.label,
    required this.incompleteMessage,
  });

  /// The colour of the code, as the caller holds it.
  final Color value;

  /// The colour drawn in the dot at the end (the toned colour, where the
  /// place tones it); [value] when the caller does not tone.
  final Color dot;
  final ValueChanged<Color> onChanged;
  final VoidCallback onSubmitted;
  final String label;
  final String incompleteMessage;

  @override
  State<KHexColorField> createState() => _KHexColorFieldState();
}

class _KHexColorFieldState extends State<KHexColorField> {
  late final TextEditingController _controller = TextEditingController(
    text: _digitsOf(widget.value),
  );
  final FocusNode _focus = FocusNode();
  bool _incomplete = false;

  @override
  void initState() {
    super.initState();
    _focus.addListener(_onFocus);
  }

  @override
  void didUpdateWidget(KHexColorField old) {
    super.didUpdateWidget(old);
    // Typing a full code echoes it back as the new value: leave the text. Any
    // other new value came from outside and replaces what is typed.
    if (old.value != widget.value &&
        parseHexColorCode(_controller.text) != widget.value) {
      _controller.text = _digitsOf(widget.value);
      _incomplete = false;
    }
  }

  @override
  void dispose() {
    _focus.removeListener(_onFocus);
    _focus.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _onFocus() => setState(() {});

  void _onText(String text) {
    final color = parseHexColorCode(text);
    setState(() => _incomplete = color == null);
    if (color != null) widget.onChanged(color);
  }

  void _submit() {
    if (!_incomplete) widget.onSubmitted();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final border = _incomplete
        ? BorderSide(color: scheme.error, width: 2)
        : _focus.hasFocus
        ? BorderSide(color: scheme.primary, width: 2)
        : BorderSide(color: scheme.outline);
    final mono = text.bodyLarge?.copyWith(
      fontWeight: FontWeight.w500,
      fontFamily: KFont.mono,
      fontFamilyFallback: KFont.monoFallback,
      color: scheme.onSurface,
    );
    // From 1.5x text the label sits above the code, so the code gets the
    // whole width of the dialog.
    final stacked = MediaQuery.textScalerOf(context).scale(14) / 14 >= 1.5;
    final label = ExcludeSemantics(
      child: Text(
        widget.label,
        style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        DecoratedBox(
          decoration: ShapeDecoration(
            shape: RoundedRectangleBorder(
              borderRadius: KRadius.xxs,
              side: border,
            ),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: KSpace.x3),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (stacked) ...[const SizedBox(height: KSpace.x2), label],
                  Row(
                    children: [
                      if (!stacked) ...[
                        label,
                        const SizedBox(width: KSpace.x2),
                      ],
                      ExcludeSemantics(child: Text('#', style: mono)),
                      Expanded(
                        child: Semantics(
                          label: widget.label,
                          textField: true,
                          child: TextField(
                            controller: _controller,
                            focusNode: _focus,
                            autocorrect: false,
                            enableSuggestions: false,
                            keyboardType: TextInputType.visiblePassword,
                            textInputAction: TextInputAction.done,
                            inputFormatters: [_hexDigitsFormatter],
                            onChanged: _onText,
                            onSubmitted: (_) => _submit(),
                            style: mono,
                            // The outer box already draws the border.
                            decoration: const InputDecoration.collapsed(
                              hintText: null,
                            ).copyWith(focusedBorder: InputBorder.none),
                          ),
                        ),
                      ),
                      const SizedBox(width: KSpace.x2),
                      DecoratedBox(
                        decoration: BoxDecoration(
                          color: widget.dot,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: scheme.onSurface.withValues(alpha: 0.15),
                          ),
                        ),
                        child: const SizedBox.square(dimension: KSpace.x6),
                      ),
                    ],
                  ),
                  if (stacked) const SizedBox(height: KSpace.x2),
                ],
              ),
            ),
          ),
        ),
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: KSpace.x4),
          child: _incomplete
              ? Padding(
                  padding: const EdgeInsets.only(top: KSpace.x1),
                  child: Semantics(
                    liveRegion: true,
                    child: Text(
                      widget.incompleteMessage,
                      style: text.bodySmall?.copyWith(color: scheme.error),
                    ),
                  ),
                )
              : null,
        ),
      ],
    );
  }
}
