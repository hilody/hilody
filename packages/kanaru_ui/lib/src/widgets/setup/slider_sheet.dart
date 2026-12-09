import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../layout/form_factor.dart';
import '../../tokens/k_layout.dart';
import '../../tokens/k_shape.dart';
import '../../tokens/k_space.dart';
import '../anchored_panel_layout.dart';
import '../k_anchored_panel.dart';
import '../k_esc_claim.dart';
import '../k_focus_ring.dart';
import '../k_gap.dart';
import '../k_modal_surface.dart';
import '../k_sheet.dart';
import '../media/seek_focus_tracker.dart';

/// One slider of [showSliderSheet], over a fixed list of [stops].
///
/// The thumb snaps to the stops by index, so the stops may be unevenly spaced
/// (1 MB, 1.5 MB, 2 MB, ...). [value] must be one of [stops]. [liveLabel]
/// names a stop ("45 s", "Off") and is shown bold above the slider while
/// dragging; [minLabel] and [maxLabel] sit under its two ends. [onCommitted]
/// runs once when the user lets go (or after a keyboard step), never while
/// dragging.
class KStopSliderSpec<T> implements KSliderSpec {
  KStopSliderSpec({
    required this.stops,
    required this.value,
    required this.liveLabel,
    required this.minLabel,
    required this.maxLabel,
    required this.onCommitted,
  }) : assert(stops.length >= 2, 'a slider needs at least two stops'),
       assert(stops.contains(value), 'value must be one of the stops');

  final List<T> stops;
  final T value;
  final String Function(T stop) liveLabel;
  final String minLabel;
  final String maxLabel;
  final ValueChanged<T> onCommitted;

  @override
  Widget build({bool autofocus = false}) =>
      _StopSlider<T>(spec: this, autofocus: autofocus);
}

/// Type-erased view of a [KStopSliderSpec], so one sheet can hold sliders of
/// different value types (seconds and percent).
abstract interface class KSliderSpec {
  /// [autofocus] puts keyboard focus on the slider as soon as it shows.
  Widget build({bool autofocus = false});
}

/// Sheet (mobile) or anchored panel (desktop, under [anchor]; a centred
/// dialog without one) with a [title], an optional [caption] and one or two
/// stop sliders. There is no button: letting go of a slider saves.
/// Completes when the sheet closes.
Future<void> showSliderSheet(
  BuildContext context, {
  required Widget title,
  Widget? caption,
  required List<KSliderSpec> sliders,
  GlobalKey? anchor,
  KAnchorAlign anchorAlign = KAnchorAlign.start,
}) {
  assert(
    sliders.isNotEmpty && sliders.length <= 2,
    'a slider sheet holds one or two sliders',
  );
  Widget body(BuildContext _) =>
      _SliderSheetBody(title: title, caption: caption, sliders: sliders);
  if (FormFactor.of(context) == FormFactor.mobile) {
    return showKSheet<void>(context, builder: body);
  }
  final rect = AnchoredPanelLayout.rectOf(anchor);
  if (rect == null) {
    return kShowDialogCard<void>(
      context,
      builder: body,
      maxWidth: KLayout.dialog,
    );
  }
  return showKAnchoredPanel<void>(
    context,
    anchor: rect,
    align: anchorAlign,
    insetRows: false,
    builder: (context) => ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: KLayout.dialog),
      child: body(context),
    ),
  );
}

/// The sliders of one sheet, so Esc can put every one back to the value it
/// had when the sheet opened.
class _SliderReverts extends InheritedWidget {
  const _SliderReverts({required this.reverts, required super.child});

  final List<VoidCallback> reverts;

  static List<VoidCallback>? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_SliderReverts>()?.reverts;

  @override
  bool updateShouldNotify(_SliderReverts oldWidget) => false;
}

class _SliderSheetBody extends StatefulWidget {
  const _SliderSheetBody({
    required this.title,
    required this.caption,
    required this.sliders,
  });

  final Widget title;
  final Widget? caption;
  final List<KSliderSpec> sliders;

  @override
  State<_SliderSheetBody> createState() => _SliderSheetBodyState();
}

class _SliderSheetBodyState extends State<_SliderSheetBody> {
  final List<VoidCallback> _reverts = [];

  /// Enter keeps what the sliders show and closes; Esc puts every slider back
  /// to its value from the opening and closes. A slider saves as it moves, so
  /// "back" is one more save.
  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.escape) {
      if (KEscClaim.take(event)) {
        for (final revert in _reverts) {
          revert();
        }
        Navigator.of(context).maybePop();
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      Navigator.of(context).maybePop();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) => Focus(
    canRequestFocus: false,
    skipTraversal: true,
    onKeyEvent: _onKey,
    child: _SliderReverts(reverts: _reverts, child: _content(context)),
  );

  Widget _content(BuildContext context) {
    final title = widget.title;
    final caption = widget.caption;
    final sliders = widget.sliders;
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(
        KSpace.x6,
        KSpace.x4,
        KSpace.x6,
        KSpace.x4,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DefaultTextStyle.merge(
            style: textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
            child: title,
          ),
          if (caption != null) ...[
            const KGap(KSpace.x1),
            DefaultTextStyle.merge(
              style: textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
              child: caption,
            ),
          ],
          for (var i = 0; i < sliders.length; i++) ...[
            const KGap(KSpace.x4),
            sliders[i].build(autofocus: i == 0),
          ],
        ],
      ),
    );
  }
}

class _StopSlider<T> extends StatefulWidget {
  const _StopSlider({required this.spec, required this.autofocus});

  final KStopSliderSpec<T> spec;
  final bool autofocus;

  @override
  State<_StopSlider<T>> createState() => _StopSliderState<T>();
}

class _StopSliderState<T> extends State<_StopSlider<T>> {
  late int _index = widget.spec.stops.indexOf(widget.spec.value);

  /// Where the slider stood when the sheet opened; Esc goes back to it.
  late final int _initial;
  List<VoidCallback>? _registry;

  /// The ring shows for keyboard focus only: a click on the slider hides it
  /// until a key moves the slider (see [SeekFocusTracker]).
  late final SeekFocusTracker _tracker = SeekFocusTracker(_rebuild);

  /// Own node, so a click can move focus to this slider (the SDK slider does
  /// not take focus from a click).
  final FocusNode _node = FocusNode(debugLabel: 'KStopSlider');

  /// Scroll distance gathered towards the next wheel / trackpad step.
  double _scroll = 0;
  bool _dragging = false;
  bool _reverted = false;

  /// A step per this much scroll, so a high-resolution wheel (many small
  /// events per notch) does not run away and a standard notch (>= 53) steps.
  static const double _stepScroll = 40;

  void _rebuild() {
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    _initial = _index;
    HardwareKeyboard.instance.addHandler(_onKey);
    // Opened by the mouse (no key down) the ring waits for the first key.
    if (widget.autofocus) _tracker.pointerFocuses();
  }

  static final _moveKeys = {
    LogicalKeyboardKey.arrowLeft,
    LogicalKeyboardKey.arrowRight,
    LogicalKeyboardKey.arrowUp,
    LogicalKeyboardKey.arrowDown,
    LogicalKeyboardKey.home,
    LogicalKeyboardKey.end,
    LogicalKeyboardKey.pageUp,
    LogicalKeyboardKey.pageDown,
  };

  /// The slider consumes its keys, so no ancestor sees them: a key that moves
  /// a focused slider shows its ring again after a click hid it.
  bool _onKey(KeyEvent event) {
    if (_tracker.focused &&
        event is! KeyUpEvent &&
        _moveKeys.contains(event.logicalKey)) {
      _tracker.keyboardDrove();
    }
    return false;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _registry?.remove(_revert);
    _registry = _SliderReverts.maybeOf(context)?..add(_revert);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    _registry?.remove(_revert);
    _tracker.dispose();
    _node.dispose();
    super.dispose();
  }

  /// Puts the slider back to its opening value, saving it if it moved.
  void _revert() {
    _reverted = true;
    if (_index == _initial) return;
    if (mounted) setState(() => _index = _initial);
    widget.spec.onCommitted(widget.spec.stops[_initial]);
  }

  /// Gathers [dy] (down is positive); one step once it adds up to
  /// [_stepScroll] the same way, up raising the value; saves like a key step.
  void _scrollBy(double dy) {
    if (dy == 0 || _dragging) return;
    if (_scroll != 0 && (_scroll < 0) != (dy < 0)) _scroll = 0;
    _scroll += dy;
    if (_scroll.abs() < _stepScroll) return;
    final up = _scroll < 0;
    // The rest stays for the next step: a fine wheel does not drift.
    _scroll -= (up ? -1 : 1) * _stepScroll;
    final next = (_index + (up ? 1 : -1)).clamp(0, _last);
    if (next != _index) _jump(next);
  }

  void _onWheel(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    GestureBinding.instance.pointerSignalResolver.register(
      event,
      (_) => _scrollBy(event.scrollDelta.dy),
    );
  }

  int get _last => widget.spec.stops.length - 1;

  /// Moves to [index] and saves it (a keyboard jump).
  void _jump(int index) {
    setState(() => _index = index);
    widget.spec.onCommitted(widget.spec.stops[index]);
  }

  @override
  Widget build(BuildContext context) {
    final spec = widget.spec;
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final small = textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          spec.liveLabel(spec.stops[_index]),
          style: textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
        ),
        Focus(
          canRequestFocus: false,
          skipTraversal: true,
          onFocusChange: _tracker.focusChanged,
          child: KFocusRing(
            focused: _tracker.keyboardFocus(dragging: false),
            radius: KRadius.sm,
            child: Listener(
              onPointerDown: (_) {
                _tracker
                  ..pointerDown()
                  ..pointerFocuses();
                _node.requestFocus();
              },
              onPointerSignal: _onWheel,
              // The fingers move the opposite way to the content: scrolling
              // up (fingers down) raises the value like a wheel. Mostly
              // vertical swipes only, so a sideways drag of the thumb does not
              // also step.
              onPointerPanZoomUpdate: (e) {
                if (e.panDelta.dy.abs() > e.panDelta.dx.abs()) {
                  _scrollBy(-e.panDelta.dy);
                }
              },
              onPointerPanZoomEnd: (_) => _scroll = 0,
              child: CallbackShortcuts(
                bindings: {
                  const SingleActivator(LogicalKeyboardKey.home): () =>
                      _jump(0),
                  const SingleActivator(LogicalKeyboardKey.end): () =>
                      _jump(_last),
                },
                child: Slider(
                  focusNode: _node,
                  autofocus: widget.autofocus,
                  value: _index.toDouble(),
                  max: _last.toDouble(),
                  divisions: _last,
                  semanticFormatterCallback: (v) =>
                      spec.liveLabel(spec.stops[v.round()]),
                  onChanged: (v) => setState(() => _index = v.round()),
                  onChangeStart: (_) => _dragging = true,
                  onChangeEnd: (v) {
                    _dragging = false;
                    // Esc went back to the opening value while the pointer
                    // was still down: the end of that drag saves nothing.
                    if (_reverted) return;
                    spec.onCommitted(spec.stops[v.round()]);
                  },
                ),
              ),
            ),
          ),
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Flexible(child: Text(spec.minLabel, style: small)),
            const KGap(KSpace.x2),
            Flexible(
              child: Text(
                spec.maxLabel,
                style: small,
                textAlign: TextAlign.end,
              ),
            ),
          ],
        ),
      ],
    );
  }
}
