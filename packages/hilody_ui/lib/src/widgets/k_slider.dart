import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../tokens/k_shape.dart';
import 'k_focus_ring.dart';
import 'k_slider_gestures.dart';
import 'media/seek_focus_tracker.dart';

export 'k_slider_gestures.dart' show KSliderDensity, KSliderDrag;

part 'k_slider_input.dart';
part 'k_slider_layers.dart';

/// The app's slider: track 4 dp, `primary` active part, `secondaryContainer`
/// inactive part, no overlay.
///
/// [onChanged] runs for every change (null locks the slider: dimmed, no focus,
/// no keys, no wheel, announced as disabled). [onCommitted] runs once when the
/// finger lets go and after each key, wheel or screen reader step, never while
/// dragging. Keys: arrows by [keyStep], Page Up / Page Down by a tenth of the
/// range, Home and End to the ends. The wheel steps [wheelStep] per 40 px of
/// scroll. Results snap to [divisions] and stay inside [min]..[max].
///
/// While a pointer drags, the slider shows the pointer's value and ignores
/// values the parent passes in; after release it shows the parent's [value].
/// A pointer cancel ends the drag like a release (the value already reported
/// is saved), so nothing stays stuck.
///
/// The parent must bring a new value back as [value] in the frame after
/// [onChanged]; steps taken before it arrives add up from the last step.
class KSlider extends StatefulWidget {
  const KSlider({
    super.key,
    required this.value,
    required this.onChanged,
    this.onCommitted,
    this.min = 0,
    this.max = 1,
    this.divisions,
    this.keyStep,
    this.wheelStep,
    this.wheel = true,
    this.drag = KSliderDrag.normal,
    this.density = KSliderDensity.regular,
    this.stepFrom,
    this.semanticLabel,
    this.valueToText,
    this.autofocus = false,
    this.autofocusViaKeyboard = false,
    this.focusOnClick = true,
  }) : assert(max > min, 'max must be above min');

  final double value;
  final double min;
  final double max;
  final int? divisions;

  /// Null locks the slider.
  final ValueChanged<double>? onChanged;
  final ValueChanged<double>? onCommitted;

  /// Arrow key step in value units. Default: one division, else 5 % of range.
  final double? keyStep;

  /// Wheel step per notch in value units. Default: [keyStep].
  final double? wheelStep;

  /// False when a parent already handles the wheel over this slider.
  final bool wheel;
  final KSliderDrag drag;
  final KSliderDensity density;

  /// Where keys, wheel and a [KSliderDrag.relativeSideways] drag start from
  /// instead of [value] (a muted volume continues from its level before the
  /// mute).
  final double? stepFrom;

  /// Name read by screen readers.
  final String? semanticLabel;

  /// Text of a value for screen readers; default is a percentage of the range.
  final String Function(double value)? valueToText;
  final bool autofocus;

  /// With [autofocus]: the slider is focused because the keyboard opened its
  /// host (Enter on a button), so its focus ring shows at once. Without it
  /// the ring waits for the first key, as after a click.
  final bool autofocusViaKeyboard;

  /// A click or tap puts keyboard focus on the slider (sheets). False for a
  /// slider in a bar whose keys belong to the page (a click must not take
  /// the arrows from the player).
  final bool focusOnClick;

  @override
  State<KSlider> createState() => _KSliderState();
}

class _KSliderState extends State<KSlider> {
  /// A step per this much scroll, so a high-resolution wheel (many small
  /// events per notch) does not run away and a standard notch (>= 53) steps.
  static const double _wheelScroll = 40;

  /// The ring shows for keyboard focus only: a click hides it until a key
  /// moves the slider.
  late final SeekFocusTracker _tracker = SeekFocusTracker(_rebuild);

  /// Own node, so a click can move focus here (the SDK slider does not take
  /// focus from a click) and keys reach [_onKey] before the SDK's own.
  final FocusNode _node = FocusNode(debugLabel: 'KSlider');

  /// Value under the pointer while it drags.
  double? _finger;
  bool _moved = false;
  double _base = 0;
  double _dx = 0;
  double _scroll = 0;

  /// Last value a key, wheel or reader step produced, until the parent's
  /// rebuild brings it back as [KSlider.value]: steps within one frame add up.
  double? _pending;

  bool get _enabled => widget.onChanged != null;
  double get _range => widget.max - widget.min;
  double get _shown => (_finger ?? widget.value).clamp(widget.min, widget.max);
  double get _origin => _pending ?? widget.stepFrom ?? widget.value;
  double get _keyStep =>
      widget.keyStep ??
      (widget.divisions != null ? _range / widget.divisions! : _range * 0.05);
  double get _wheelStep => widget.wheelStep ?? _keyStep;
  double get _pad => widget.density.thumbRadius;

  /// Width of the slider on screen (the box the pointer positions use).
  double get _width => (context.size?.width ?? 1);

  String _text(double v) =>
      widget.valueToText?.call(v) ??
      '${((v - widget.min) / _range * 100).round()}%';

  void _rebuild() {
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    _node.onKeyEvent = (_, event) => _onKey(event);
    // Opened by the mouse (no key down) the ring waits for the first key.
    if (widget.autofocus && !widget.autofocusViaKeyboard) {
      _tracker.pointerFocuses();
    }
  }

  @override
  void didUpdateWidget(KSlider old) {
    super.didUpdateWidget(old);
    _pending = null;
    // Locked mid-drag: the drag is over, nothing is left holding the value.
    if (!_enabled) _finger = null;
  }

  @override
  void dispose() {
    _tracker.dispose();
    _node.dispose();
    super.dispose();
  }

  /// For the part files: [setState] is protected outside the state class.
  void _update(VoidCallback change) => setState(change);

  @override
  Widget build(BuildContext context) {
    final shown = _shown;
    final step = _keyStep;
    return Semantics(
      container: true,
      slider: true,
      enabled: _enabled,
      focusable: _enabled,
      focused: _tracker.focused,
      label: widget.semanticLabel,
      value: _text(shown),
      // What the actions below do, muted level included.
      increasedValue: _text(_snap(_origin + step)),
      decreasedValue: _text(_snap(_origin - step)),
      onIncrease: _enabled ? () => _step(_origin + step) : null,
      onDecrease: _enabled ? () => _step(_origin - step) : null,
      child: ExcludeSemantics(
        child: Focus(
          canRequestFocus: false,
          skipTraversal: true,
          onFocusChange: _tracker.focusChanged,
          child: Listener(
            onPointerDown: (_) {
              _tracker
                ..pointerDown()
                ..pointerFocuses();
              if (_enabled && widget.focusOnClick) _node.requestFocus();
            },
            onPointerSignal: _onWheel,
            // The fingers move the opposite way to the content: scrolling up
            // (fingers down) raises the value like a wheel. Mostly vertical
            // swipes of an exclusive slider only: it claims them so a sheet
            // stays put. On any other slider the swipe belongs to the page.
            onPointerPanZoomUpdate: (e) {
              if (widget.drag == KSliderDrag.exclusive &&
                  e.panDelta.dy.abs() > e.panDelta.dx.abs()) {
                _scrollBy(-e.panDelta.dy);
              }
            },
            onPointerPanZoomEnd: (_) => _scroll = 0,
            child: _slider(context),
          ),
        ),
      ),
    );
  }
}
