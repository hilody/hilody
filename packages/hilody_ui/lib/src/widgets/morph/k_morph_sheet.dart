import 'dart:async' show Completer, scheduleMicrotask;
import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/gestures.dart' show kTouchSlop;
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../../tokens/k_modal.dart';
import '../../tokens/k_motion.dart';
import '../../tokens/k_shape.dart';
import '../k_covered_layer.dart';
import '../k_floating_block.dart';
import '../pull/k_pull_area.dart';
import '../pull/k_pull_controller.dart';
import '../pull/k_pull_scope.dart';

part 'k_morph_strip.dart';
part 'k_morph_target.dart';

/// Where a [KMorphSheet] is. [moving] covers both a finger and a spring.
enum KMorphPhase { moving, full, strip, closed }

/// A page over [behind] that follows the finger down and lands as the strip of
/// a [KMorphStrip] placed somewhere in [behind], or closes when there is no
/// [strip]. Not a route and not a bottom sheet.
///
/// The page drags itself from a [KPullArea] of its choice, fed by
/// `KPullScope.maybeOf(context)?.start()`. It is always laid out at the full
/// size of this widget and only clipped and moved, never resized or scaled, so
/// a platform view inside it is not relaid out while it moves. It stays in the
/// tree, offstage, while it is a strip.
///
/// [strip] is built twice while the page moves (in the [KMorphStrip] and on the
/// moving page), so it must hold no [GlobalKey].
class KMorphSheet extends StatefulWidget {
  const KMorphSheet({
    super.key,
    required this.behind,
    this.page,
    this.strip,
    this.stripLabel,
    this.label,
    this.onPhase,
    this.onClosing,
  });

  final Widget behind;

  /// Slides up from the bottom when it stops being null. A page dropped and put
  /// back within one frame is not taken as a new one.
  final Widget? page;

  /// Content of the strip; null makes a pull down close the sheet.
  final Widget? strip;

  /// What a screen reader says for the strip.
  final String? stripLabel;

  /// The name of the open page.
  final String? label;

  final ValueChanged<KMorphPhase>? onPhase;

  /// A close has started, by [KMorphSheetState.close] or by a pull. Its end is
  /// [KMorphPhase.closed], which a sheet without a ticker reaches late.
  final VoidCallback? onClosing;

  static KMorphSheetState of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_KMorphScope>()!.state;

  /// Whether the enclosing sheet has a strip to place in a [KMorphStrip].
  /// Rebuilds [context] only when that changes, not with the strip's content.
  static bool hasStripOf(BuildContext context) =>
      InheritedModel.inheritFrom<_KMorphScope>(context, aspect: true)?.strip !=
      null;

  /// Whether the enclosing sheet's page is over what holds [context]. Rebuilds
  /// [context] only when that changes.
  static bool isUpOf(BuildContext context) =>
      InheritedModel.inheritFrom<_KMorphScope>(
        context,
        aspect: false,
      )?.phase.isUp ??
      false;

  @override
  State<KMorphSheet> createState() => KMorphSheetState();
}

class KMorphSheetState extends State<KMorphSheet>
    with SingleTickerProviderStateMixin {
  /// Release rule: faster than this follows the finger, else this share of
  /// the way is enough.
  static const double _flick = 600;
  static const double _share = 0.25;

  /// The strip's place while no [KMorphTarget] is on screen.
  static const double stripHeight = 48;
  static const double _margin = 16;

  /// 1 is the open page, 0 the strip (or below the screen).
  late final _anim = AnimationController.unbounded(vsync: this);
  late final _pull = KPullController(
    animation: _anim,
    dpPerStep: (_) => math.max(1, _slot.top),
  );
  final _focus = FocusScopeNode(debugLabel: 'KMorphSheet');

  var _phase = KMorphPhase.closed;

  /// Opening and closing go to the bottom edge even when there is a strip.
  var _bottom = false;
  Completer<void>? _closing;

  /// Where the page was last sent: 1 the open page, 0 the strip.
  var _heading = 1;

  /// Counts the runs of [_go]: `onPhase` may start a newer one.
  int _latestRun = 0;

  /// The shape goes from [_m0] to [_mTo] while the value goes from [_v0] to
  /// [_vTo]: 0 is the page's frame, 1 the strip's.
  double _v0 = 0, _vTo = 0, _m0 = 0, _mTo = 0;

  double get _m {
    if (_m0 == _mTo) return _m0;
    final span = _vTo - _v0;
    final done = span == 0 ? 1.0 : ((_anim.value - _v0) / span).clamp(0.0, 1.0);
    return lerpDouble(_m0, _mTo, done)!;
  }

  Size _size = Size.zero;
  double _inset = 0;
  _KMorphTargetState? _target;
  Rect? _stripRect;
  int? _pointer;
  KPullDrag? _drag;

  bool get _toBottom => _bottom || widget.strip == null;

  /// Where the value's 0 is: below the screen, or the strip.
  Rect get _slot => _toBottom
      ? Rect.fromLTWH(0, _size.height, _size.width, _size.height)
      : _place;

  /// The shape the frame takes as a strip, wherever the page is heading.
  Rect get _place {
    return _stripRect ??
        Rect.fromLTWH(
          _margin,
          _size.height - math.max(_inset, 8) - stripHeight,
          _size.width - 2 * _margin,
          stripHeight,
        );
  }

  /// Reads where the target is now. The dock it sits in may have changed.
  void _measure() {
    // An empty target has no place to give; keep the last one.
    if (widget.strip == null) return;
    // Render boxes cannot be read while the frame is being built.
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      return;
    }
    final target = _target?.context.findRenderObject();
    final self = context.findRenderObject();
    _stripRect =
        target is RenderBox && target.hasSize && target.attached && self != null
        ? target.localToGlobal(Offset.zero, ancestor: self) & target.size
        : null;
  }

  @override
  void initState() {
    super.initState();
    _anim.addListener(_measure);
    if (widget.page != null) _open();
  }

  @override
  void didUpdateWidget(KMorphSheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.page == null && widget.page != null) _open();
    if (oldWidget.page != null && widget.page == null) {
      _pull.interrupt();
      _phase = KMorphPhase.closed;
      _closing?.complete();
      _closing = null;
    }
  }

  void _open() {
    _phase = KMorphPhase.moving;
    _bottom = true;
    _heading = 1;
    _m0 = _mTo = 0;
    _anim.value = 0;
    // After the first layout: the size is needed, and the owner may not be
    // told anything while it builds.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || widget.page == null || _closing != null) return;
      final runBefore = _latestRun;
      widget.onPhase?.call(KMorphPhase.moving);
      if (runBefore == _latestRun) _go(1);
    });
  }

  @override
  void dispose() {
    _pull.dispose();
    _anim.dispose();
    _focus.dispose();
    _closing?.complete();
    super.dispose();
  }

  void _setPhase(KMorphPhase phase) {
    if (!mounted || phase == _phase) return;
    setState(() => _phase = phase);
    if (phase == KMorphPhase.full) {
      // With reduced motion no frame has been built yet, and the page still
      // refuses focus.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _phase == KMorphPhase.full) _focus.requestFocus();
      });
    }
    widget.onPhase?.call(phase);
  }

  /// Moves the destination of the value without moving the page.
  void _rebase({required bool bottom}) {
    final top = _slot.top * (1 - _anim.value);
    // Hold the shape: its range is in the old values.
    _m0 = _mTo = _m;
    _bottom = bottom;
    _anim.value = 1 - top / math.max(1, _slot.top);
  }

  void _morph(double vTo, double mTo) {
    final m = _m;
    _v0 = _anim.value;
    _m0 = m;
    _vTo = vTo;
    _mTo = mTo;
  }

  Future<void> _go(int to, {double speed = 0}) async {
    final run = ++_latestRun;
    _heading = to;
    _pull.interrupt();
    _measure();
    if (to == 0 && _bottom && _closing == null) _rebase(bottom: false);
    _morph(to.toDouble(), _closing != null ? _m : 1.0 - to);
    _setPhase(KMorphPhase.moving);
    if (run != _latestRun || !mounted) return;
    final arrived = await _pull.settle(
      to,
      dpPerSecond: speed,
      spring: KSpring.gentle,
      animate: !MediaQuery.disableAnimationsOf(context),
    );
    if (run != _latestRun || arrived == null) return;
    if (!mounted || widget.page == null) return;
    if (to == 1) {
      _bottom = false;
      _setPhase(KMorphPhase.full);
    } else if (_closing != null) {
      _closed();
    } else {
      _setPhase(KMorphPhase.strip);
    }
  }

  void _closed() {
    final closing = _closing;
    _closing = null;
    _setPhase(KMorphPhase.closed);
    closing?.complete();
  }

  bool get _usable => widget.page != null && _closing == null;

  /// Opens the page from the strip, or back up from wherever it is.
  void expand() {
    if (!_usable || _phase == KMorphPhase.full) return;
    // With no strip left there is no shape to grow from.
    if (_phase == KMorphPhase.closed ||
        _phase == KMorphPhase.strip && widget.strip == null) {
      _m0 = _mTo = 0;
    }
    if (_phase == KMorphPhase.closed) {
      _bottom = true;
      _anim.value = 0;
    }
    _go(1);
  }

  /// Shrinks the page into the strip; closes it when there is no strip.
  void minimize() {
    if (!_usable ||
        _phase == KMorphPhase.strip ||
        _phase == KMorphPhase.closed ||
        // Already on its way: a second spring would start from rest.
        _phase == KMorphPhase.moving &&
            !_pull.dragging &&
            !_bottom &&
            _vTo == 0) {
      return;
    }
    widget.strip == null ? close() : _go(0);
  }

  /// Slides the page away. Done once it is gone; the owner then drops [page].
  Future<void> close() => _close(0);

  Future<void> _close(double speed) {
    if (_closing case final closing?) return closing.future;
    if (widget.page == null || _phase == KMorphPhase.closed) {
      return Future.value();
    }
    final closing = _closing = Completer<void>();
    widget.onClosing?.call();
    // The owner may have dropped the page.
    if (!identical(_closing, closing)) return closing.future;
    if (_phase == KMorphPhase.strip) {
      _closed();
    } else {
      _pull.interrupt();
      _measure();
      _rebase(bottom: true);
      _go(0, speed: speed);
    }
    return closing.future;
  }

  /// Drags the open or moving page. [KPullDrag.dead] while it cannot.
  KPullDrag startDrag() => _startDrag(fromStrip: false);

  KPullDrag _startDrag({required bool fromStrip}) {
    final from = fromStrip ? _phase == KMorphPhase.strip : _phase.isUp;
    if (!_usable || !from || _pull.dragging) return KPullDrag.dead;
    _pull.interrupt();
    _measure();
    if (_bottom) _rebase(bottom: false);
    _morph(fromStrip ? 1 : _anim.value, fromStrip ? 0 : _m);
    final caught = _anim.value;
    final drag = _pull.dragStart(
      origin: fromStrip ? 0 : 1,
      limit: 1,
      min: 0,
      max: 1,
      onRelease: (_, speed) => _release(fromStrip, caught, speed),
      // A cancel can come from a widget being removed, when nothing may be
      // rebuilt yet.
      onCancel: () => scheduleMicrotask(() {
        if (mounted && _usable && !_pull.dragging) {
          _release(fromStrip, caught, 0);
        }
      }),
    );
    _drag = drag;
    _setPhase(KMorphPhase.moving);
    return drag;
  }

  void _release(bool fromStrip, double caught, double speed) {
    // A finger that only held the page lets it go on: a second tap while it
    // opens must not send it back.
    final held = (_anim.value - caught).abs() * _slot.top < kTouchSlop;
    final up = speed.abs() > _flick
        ? speed > 0
        : held
        ? _heading == 1
        : _anim.value > (fromStrip ? _share : 1 - _share);
    if (up) {
      _go(1, speed: speed);
    } else if (widget.strip == null && !fromStrip) {
      _close(speed);
    } else {
      _go(0, speed: speed);
    }
  }

  // A recognizer can win on down or after a move. The Listener sees the event
  // first, then the live drag keeps its pointer until release.
  void _track(PointerEvent event) {
    if (!_pull.dragging) _pointer = event.pointer;
  }

  @override
  Widget build(BuildContext context) {
    _inset = MediaQuery.viewPaddingOf(context).bottom;
    final page = widget.page;
    return Listener(
      onPointerDown: _track,
      onPointerMove: _track,
      onPointerCancel: (event) {
        if (_pointer == event.pointer) _drag?.cancel();
      },
      child: _KMorphScope(
        state: this,
        phase: _phase,
        strip: page == null || _phase == KMorphPhase.closed
            ? null
            : widget.strip,
        label: widget.stripLabel,
        child: LayoutBuilder(
          builder: (context, constraints) {
            if (_size != constraints.biggest) {
              _size = constraints.biggest;
              // The strip has moved, and a finger holding still would not
              // make the value measure it again.
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) setState(_measure);
              });
            }
            return AnimatedBuilder(
              animation: _anim,
              builder: (context, _) => Stack(
                fit: StackFit.expand,
                children: [
                  KCoveredLayer(
                    up: _phase.isUp,
                    covered: _phase == KMorphPhase.full,
                    child: widget.behind,
                  ),
                  if (page != null) ..._layers(context, page),
                  if (page != null && _phase == KMorphPhase.moving)
                    KPullArea(
                      onStart: startDrag,
                      child: const SizedBox.expand(),
                    ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  /// The dim over [KMorphSheet.behind] and the page in its frame.
  List<Widget> _layers(BuildContext context, Widget page) {
    final scheme = Theme.of(context).colorScheme;
    final hidden = !_phase.isUp;
    final full = _phase == KMorphPhase.full;
    final slot = _slot;
    final top = slot.top * (1 - _anim.value);
    final m = _m;
    final place = _place;
    double ramp(double value, double over) => (value / over).clamp(0.0, 1.0);
    final frame = Rect.fromLTRB(
      lerpDouble(0, place.left, m)!,
      top,
      lerpDouble(_size.width, place.right, m)!,
      top + lerpDouble(_size.height, place.height, m)!,
    );
    final radius = KRadius.floating.topLeft.x;
    // At rest the corners are the place's: round for a square one.
    final rest = place.shortestSide / 2;
    final corners = BorderRadius.vertical(
      top: Radius.circular(lerpDouble(radius * ramp(top, 48), rest, m)!),
      bottom: Radius.circular(rest * m),
    );
    final veil = 1 - ramp(0.88 - m, 0.4);
    final copy = ramp(m - 0.65, 0.3);
    final strip = widget.strip;
    return [
      IgnorePointer(
        child: ColoredBox(
          color: KModalScrim.of(
            scheme,
            hidden
                ? 0
                : KModalScrim.light *
                      (1 - ramp(top, math.max(1, slot.top))) *
                      ramp(top, 8),
          ),
        ),
      ),
      Positioned.fromRect(
        rect: frame,
        child: IgnorePointer(
          ignoring: !full,
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: corners,
              boxShadow: [
                if (!hidden && !full)
                  BoxShadow.lerp(
                    BoxShadow(
                      color: scheme.shadow.withValues(
                        alpha: 0.26 * ramp(top, 24),
                      ),
                      offset: const Offset(0, -3),
                      blurRadius: 18,
                    ),
                    BoxShadow(
                      color: scheme.shadow.withValues(
                        alpha: KFloatingBlock.shadowAlpha,
                      ),
                      offset: KFloatingBlock.shadowOffset,
                      blurRadius: KFloatingBlock.shadowBlur,
                    ),
                    m,
                  )!,
              ],
            ),
            child: ClipRRect(
              borderRadius: corners,
              clipBehavior: full || hidden ? Clip.none : Clip.antiAlias,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  KCoveredLayer(
                    up: true,
                    covered: hidden,
                    child: OverflowBox(
                      alignment: Alignment.topCenter,
                      minWidth: _size.width,
                      maxWidth: _size.width,
                      minHeight: _size.height,
                      maxHeight: _size.height,
                      // The status bar gap closes once the page leaves the top.
                      child: Transform.translate(
                        offset: Offset(
                          0,
                          -MediaQuery.paddingOf(context).top * ramp(top, 48),
                        ),
                        child: FocusScope(
                          node: _focus,
                          child: Semantics(
                            scopesRoute: full,
                            namesRoute: full && widget.label != null,
                            label: full ? widget.label : null,
                            explicitChildNodes: true,
                            child: KPullScope(onStart: startDrag, child: page),
                          ),
                        ),
                      ),
                    ),
                  ),
                  // A plain colour over the page: opacity on a platform view
                  // costs a layer change on every frame.
                  if (!hidden && veil > 0)
                    ColoredBox(
                      color: scheme.surfaceContainerHigh.withValues(
                        alpha: veil,
                      ),
                    ),
                  if (!hidden && copy > 0 && strip != null)
                    Align(
                      alignment: Alignment.topCenter,
                      child: ExcludeSemantics(
                        child: Opacity(
                          opacity: copy,
                          child: Material(
                            type: MaterialType.transparency,
                            child: SizedBox(
                              width: place.width,
                              height: place.height,
                              child: strip,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    ];
  }
}

extension on KMorphPhase {
  /// The page is on screen.
  bool get isUp => this == KMorphPhase.moving || this == KMorphPhase.full;
}

/// Aspects: true is whether there is a strip, false whether the page is up.
class _KMorphScope extends InheritedModel<bool> {
  const _KMorphScope({
    required this.state,
    required this.phase,
    required this.strip,
    required this.label,
    required super.child,
  });

  final KMorphSheetState state;
  final KMorphPhase phase;
  final Widget? strip;
  final String? label;

  @override
  bool updateShouldNotify(_KMorphScope old) =>
      phase != old.phase || strip != old.strip || label != old.label;

  @override
  bool updateShouldNotifyDependent(_KMorphScope old, Set<bool> aspects) =>
      aspects.contains(true) && (strip == null) != (old.strip == null) ||
      aspects.contains(false) && phase.isUp != old.phase.isUp;
}
