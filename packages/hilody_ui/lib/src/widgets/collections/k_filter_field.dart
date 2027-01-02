import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../../icons/k_icons.dart';
import '../../tokens/k_shape.dart';
import '../../tokens/k_space.dart';
import '../form/k_field_escape.dart';
import '../k_icon_button.dart';

/// Outlined field under the sort bar. Filters only the list in view; the
/// caller listens to [controller]. The caller owns [controller]; the ✕ button
/// and Esc clear it, report the empty text through [onChanged] (so an applied
/// filter clears with the text) and then call [onClose].
///
/// On Android and iOS a touch tap outside the focused field unfocuses it (the
/// keyboard closes, the text stays) and still reaches what was tapped; a drag
/// (scrolling the list) keeps the focus. Other platforms and pointer kinds
/// keep the framework default.
class KFilterField extends StatefulWidget {
  const KFilterField({
    super.key,
    required this.controller,
    required this.hint,
    required this.onClose,
    this.closeTooltip,
    this.onChanged,
    this.onSubmitted,
    this.autofocus,
    this.persistent = false,
    this.enabled = true,
    this.focusNode,
    this.onSearch,
    this.searchTooltip,
  }) : assert(
         onSearch == null || (persistent && searchTooltip != null),
         'a search button belongs to a named, persistent field',
       );

  final TextEditingController controller;
  final String hint;
  final VoidCallback onClose;
  final String? closeTooltip;
  final ValueChanged<String>? onChanged;

  /// Enter (or the keyboard's search key): for a field that runs a search
  /// instead of filtering as it is typed.
  final ValueChanged<String>? onSubmitted;

  /// Takes the keyboard when it appears. Null means yes for a field that is
  /// opened on demand and no for a [persistent] one (a field that is always on
  /// the page must not pop the keyboard on every visit). Off too for a field
  /// above a list in a picker, where the list is what the user acts on first.
  final bool? autofocus;

  /// A field that is always on the page (a store's search): pill on
  /// `surfaceContainerHighest`, search icon, ✕ only while there is text. The
  /// ✕ and Esc clear the text but never close it, so [onClose] is not called;
  /// Esc on an empty field is left to whatever is above (a dialog, the page).
  final bool persistent;

  /// False dims the field and blocks typing or clearing (e.g. while offline).
  final bool enabled;

  /// For a caller that moves focus back to the field; it owns the node.
  final FocusNode? focusNode;

  /// A [persistent] field that runs a search on demand: its one button, at
  /// the end of the pill, searches. No leading icon and no ✕ (Esc clears).
  final VoidCallback? onSearch;

  /// Tooltip and screen-reader name of the search button.
  final String? searchTooltip;

  /// Height at 100 % text.
  static const double height = 48;

  /// Height of the field at [scaler]: one line of `bodyLarge` (16 sp, line
  /// height 1.5) and its padding, never under [height]. For a caller that
  /// reserves the room itself.
  static double heightFor(TextScaler scaler) =>
      math.max(height, scaler.scale(16) * 1.5 + 2 * KSpace.x3);

  @override
  State<KFilterField> createState() => _KFilterFieldState();
}

class _KFilterFieldState extends State<KFilterField> {
  final _own = FocusNode();
  FocusNode get _focus => widget.focusNode ?? _own;

  /// The touch that went down outside the field while it had focus.
  int? _downPointer;
  Offset _downPosition = Offset.zero;

  bool get _touchPlatform =>
      defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS;

  @override
  void initState() {
    super.initState();
    // Opened on demand: the text field's own autofocus yields while something
    // else holds focus, and the page or the button just clicked does, so the
    // typing would go to the page's shortcuts. A field that comes back with
    // its text (the page is visited again) leaves focus where it is.
    if (widget.persistent ||
        !widget.enabled ||
        !(widget.autofocus ?? true) ||
        widget.controller.text.isNotEmpty) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  @override
  void dispose() {
    _own.dispose();
    super.dispose();
  }

  void _onTapOutside(PointerDownEvent event) {
    if (event.kind != PointerDeviceKind.touch) {
      // The framework default for a mouse, stylus or trackpad.
      Actions.maybeInvoke(
        context,
        EditableTextTapOutsideIntent(
          focusNode: _focus,
          pointerDownEvent: event,
        ),
      );
      return;
    }
    _downPointer = event.pointer;
    _downPosition = event.position;
  }

  void _onTapUpOutside(PointerUpEvent event) {
    final tapped =
        _downPointer == event.pointer &&
        (event.position - _downPosition).distance <= kTouchSlop;
    _downPointer = null;
    if (tapped) _focus.unfocus();
  }

  void _close() {
    widget.controller.clear();
    widget.onChanged?.call('');
    if (!widget.persistent) widget.onClose();
  }

  @override
  Widget build(BuildContext context) {
    final persistent = widget.persistent;
    final controller = widget.controller;
    final scheme = Theme.of(context).colorScheme;
    final radius = persistent ? KRadius.full : KRadius.md;
    OutlineInputBorder border(BorderSide side) =>
        OutlineInputBorder(borderRadius: radius, borderSide: side);
    final rest = persistent
        ? BorderSide.none
        : BorderSide(color: scheme.outlineVariant);
    return KFieldEscape(
      controller: controller,
      onEscape: _close,
      canEscape: () =>
          widget.enabled &&
          !(widget.persistent && widget.controller.text.isEmpty),
      child: Opacity(
        opacity: widget.enabled ? 1 : 0.38,
        child: SizedBox(
          height: KFilterField.heightFor(MediaQuery.textScalerOf(context)),
          child: ListenableBuilder(
            listenable: controller,
            builder: (context, _) => TextField(
              controller: controller,
              focusNode: _focus,
              enabled: widget.enabled,
              autofocus: widget.enabled && (widget.autofocus ?? !persistent),
              onTapOutside: _touchPlatform ? _onTapOutside : null,
              onTapUpOutside: _touchPlatform ? _onTapUpOutside : null,
              onChanged: widget.onChanged,
              onSubmitted: widget.onSubmitted,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: widget.hint,
                hintMaxLines: 1,
                filled: persistent,
                fillColor: persistent ? scheme.surfaceContainerHighest : null,
                isDense: true,
                contentPadding: EdgeInsets.symmetric(
                  // No leading icon: the words keep off the round end.
                  horizontal: widget.onSearch == null ? KSpace.x3 : KSpace.x4,
                  vertical: KSpace.x3,
                ),
                prefixIcon: widget.onSearch != null
                    ? null
                    : Icon(persistent ? KIcons.search : KIcons.filter),
                suffixIcon: widget.onSearch != null
                    ? KIconButton(
                        tooltip: widget.searchTooltip!,
                        onPressed: widget.enabled ? widget.onSearch : null,
                        icon: KIcons.search,
                      )
                    : !widget.enabled || (persistent && controller.text.isEmpty)
                    ? null
                    : KIconButton(
                        tooltip:
                            widget.closeTooltip ??
                            MaterialLocalizations.of(context)
                                .closeButtonTooltip,
                        onPressed: _close,
                        icon: KIcons.close,
                      ),
                border: border(rest),
                enabledBorder: border(rest),
                disabledBorder: border(rest),
                focusedBorder: border(
                  BorderSide(color: scheme.primary, width: 2),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
