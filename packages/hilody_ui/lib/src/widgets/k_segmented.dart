import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:material_ui/material_ui.dart';

import '../layout/form_factor.dart';
import '../tokens/k_shape.dart';
import 'k_segmented_parts.dart';

/// One segment of a [KSegmented].
class KSegment<T> {
  const KSegment({
    required this.value,
    required this.label,
    this.enabled = true,
    this.leading,
    this.icon,
    this.selectedIcon,
  }) : assert(
         (icon == null) == (selectedIcon == null),
         'icon and selectedIcon come together',
       ),
       assert(icon == null || leading == null, 'icon excludes leading');

  final T value;

  /// The spoken name; with [icon] it is also the tooltip.
  final String label;

  /// An icon in place of the label text, with [selectedIcon] (the filled one)
  /// while chosen. Given together, not with [leading]; every segment of a
  /// control has icons or none does.
  final IconData? icon;
  final IconData? selectedIcon;

  /// A small picture before the label (for example the colour dots of a
  /// plugin's own colours). Decoration only: the label is the spoken name.
  final Widget? leading;

  /// False dims the segment (M3 disabled opacity); it cannot be tapped, takes
  /// no focus and the arrow keys step over it. Semantics report it disabled.
  final bool enabled;
}

/// 2 to 4 short text values, always visible, one chosen: only the chosen
/// segment is tinted (tonal fill), no check mark. At least 48 dp tall on touch
/// shells, 36 on desktop; taller when the text scale needs it.
///
/// On touch shells the segments stack vertically (full width, one per row,
/// same look) at 200 % text or when the labels do not fit one line; desktop
/// keeps one row. Up / Down then move between segments.
///
/// With icons on every segment the control is icon-only: one row at a fixed
/// height at any text scale, the chosen icon filled, [KSegment.label] as the
/// tooltip and the spoken name.
///
/// Uses a [LayoutBuilder] to measure the labels, so it must not sit under
/// `IntrinsicWidth` / `IntrinsicHeight` (Flutter throws when a parent asks
/// for intrinsics).
///
/// Tab walks the segments, the arrow keys move focus to the next enabled
/// segment, Enter / Space choose the focused one. Semantics: one node per
/// segment, `selected` for the chosen, all in one mutually exclusive group.
class KSegmented<T> extends StatefulWidget {
  const KSegmented({
    super.key,
    required this.segments,
    required this.value,
    required this.onChanged,
    this.semanticLabel,
    this.comfortable = false,
    this.trackColor,
  });

  final List<KSegment<T>> segments;
  final T value;
  final ValueChanged<T> onChanged;

  /// Spoken name of the whole group.
  final String? semanticLabel;

  /// A roomier control for a row of its own (a customise sheet): 40 dp on
  /// desktop instead of 36. The touch shells are 48 either way.
  final bool comfortable;

  /// The track behind the segments; default `surfaceContainerHigh`. Set it
  /// where the surface around the control has that colour (a desktop panel).
  final Color? trackColor;

  @override
  State<KSegmented<T>> createState() => _KSegmentedState<T>();
}

class _MoveFocus extends Intent {
  const _MoveFocus(this.delta);
  final int delta;
}

class _KSegmentedState<T> extends State<KSegmented<T>> {
  late List<FocusNode> _nodes = _makeNodes();

  @override
  void initState() {
    super.initState();
    assert(
      _valid,
      'a segmented control holds 2 to 4 segments, all with icons or none',
    );
  }

  bool get _valid =>
      widget.segments.length >= 2 &&
      widget.segments.length <= 4 &&
      widget.segments.every((s) => (s.icon != null) == _iconOnly);

  bool get _iconOnly => widget.segments.first.icon != null;

  List<FocusNode> _makeNodes() => [
    for (var i = 0; i < widget.segments.length; i++)
      FocusNode(debugLabel: 'KSegmented $i'),
  ];

  @override
  void didUpdateWidget(KSegmented<T> old) {
    super.didUpdateWidget(old);
    assert(
      _valid,
      'a segmented control holds 2 to 4 segments, all with icons or none',
    );
    if (old.segments.length != widget.segments.length) {
      for (final n in _nodes) {
        n.dispose();
      }
      _nodes = _makeNodes();
    }
  }

  @override
  void dispose() {
    for (final n in _nodes) {
      n.dispose();
    }
    super.dispose();
  }

  void _move(int from, int delta) {
    // Steps over disabled segments: they cannot take focus.
    var to = from + delta;
    while (to >= 0 && to < _nodes.length) {
      if (widget.segments[to].enabled) {
        _nodes[to].requestFocus();
        return;
      }
      to += delta;
    }
  }

  Widget _segmentAt(int i, double minHeight, bool stacked, bool rtl) {
    final keys = stacked
        ? const {
            SingleActivator(LogicalKeyboardKey.arrowUp): _MoveFocus(-1),
            SingleActivator(LogicalKeyboardKey.arrowDown): _MoveFocus(1),
          }
        : {
            const SingleActivator(LogicalKeyboardKey.arrowLeft): _MoveFocus(
              rtl ? 1 : -1,
            ),
            const SingleActivator(LogicalKeyboardKey.arrowRight): _MoveFocus(
              rtl ? -1 : 1,
            ),
          };
    return Shortcuts(
      shortcuts: keys,
      child: Actions(
        actions: {
          _MoveFocus: CallbackAction<_MoveFocus>(
            onInvoke: (intent) {
              _move(i, intent.delta);
              return null;
            },
          ),
        },
        child: KSegmentedPart(
          label: widget.segments[i].label,
          leading: widget.segments[i].leading,
          icon: widget.segments[i].icon,
          selectedIcon: widget.segments[i].selectedIcon,
          selected: widget.segments[i].value == widget.value,
          focusNode: _nodes[i],
          onTap: widget.segments[i].enabled
              ? () => widget.onChanged(widget.segments[i].value)
              : null,
          minHeight: minHeight,
          radius: stacked ? KRadius.md : KRadius.full,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final mobile = FormFactor.of(context) == FormFactor.mobile;
    final height = mobile ? 48.0 : (widget.comfortable ? 40.0 : 36.0);
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return LayoutBuilder(
      builder: (context, constraints) {
        // Touch shells stack the segments at 200 % text, or when the labels
        // would not fit on one line; desktop always keeps one row.
        final stacked =
            mobile &&
            !_iconOnly &&
            (MediaQuery.textScalerOf(context).scale(100) >= 200 ||
                (constraints.hasBoundedWidth &&
                    !kSegmentedLabelsFit(context, [
                      for (final s in widget.segments) s.label,
                    ], constraints.maxWidth)));
        final count = widget.segments.length;
        return Semantics(
          container: true,
          label: widget.semanticLabel,
          child: Container(
            // Grows with the text scale: never clips a label.
            constraints: BoxConstraints(minHeight: height),
            padding: const EdgeInsets.all(kSegmentedTrackPad),
            decoration: ShapeDecoration(
              color: widget.trackColor ?? scheme.surfaceContainerHigh,
              shape: KShape.of(stacked ? KRadius.lg : KRadius.full),
            ),
            child: stacked
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (var i = 0; i < count; i++)
                        _segmentAt(i, height, true, rtl),
                    ],
                  )
                : _iconOnly
                // Icons never wrap: fixed height, no equal-height pass.
                ? Row(
                    children: [
                      for (var i = 0; i < count; i++)
                        Expanded(
                          child: _segmentAt(
                            i,
                            height - 2 * kSegmentedTrackPad,
                            false,
                            rtl,
                          ),
                        ),
                    ],
                  )
                // Equal-height segments: one wrapped label grows them all.
                : IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (var i = 0; i < count; i++)
                          Expanded(
                            child: _segmentAt(
                              i,
                              height - 2 * kSegmentedTrackPad,
                              false,
                              rtl,
                            ),
                          ),
                      ],
                    ),
                  ),
          ),
        );
      },
    );
  }
}
