import 'dart:math' as math;

import 'package:flutter/foundation.dart' show precisionErrorTolerance;
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

import '../tokens/k_motion.dart';
import 'k_busy_modal_scope.dart';

/// Shared by the drag coordinator, the layout probe and the grip. Only the
/// grip listens to the selected stop. Spring ticks go straight to layout.
class KSheetExtentScope extends InheritedWidget {
  const KSheetExtentScope({
    super.key,
    required this.controller,
    required super.child,
  });

  final KSheetExtentController controller;

  static KSheetExtentController? of(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<KSheetExtentScope>()
      ?.controller;

  @override
  bool updateShouldNotify(KSheetExtentScope oldWidget) =>
      oldWidget.controller != controller;
}

class KSheetExtentController {
  KSheetExtentController(TickerProvider vsync)
    : _pixels = AnimationController.unbounded(vsync: vsync);

  final AnimationController _pixels;
  final expanded = ValueNotifier<bool?>(null);
  bool _atFull = false;

  /// Two stops exist; [_active] while the keyboard is down too.
  bool _two = false;
  bool _active = false;
  double _fit = 0;

  /// Set to measure the content again; the scroll range that found it long.
  VoidCallback? _remeasure;
  double? _longRange;
  double? _range;
  double _low = 0;
  double _full = 0;
  bool _held = false;
  VoidCallback? _deferred;
  double _visible = 0;

  double get _value => _pixels.value.clamp(_low, _full);
  bool get aboveLow => _active && _value > _low;
  bool get between => aboveLow && _value < _full;

  /// A list reports how far it scrolls: when all of it would fit, the content
  /// has become shorter (or the window taller) and is measured again.
  void scrollable(double range) {
    _range = range;
    if (!_two || _held || range == _longRange) return;
    if (_visible + range > _fit) return;
    _longRange = range;
    _remeasure?.call();
  }

  void hold() => _held = true;

  void unhold() {
    _held = false;
    _deferred?.call();
    final range = _range;
    if (range != null) scrollable(range);
  }

  /// Consume the part of a finger movement between the two stops.
  double drag(double down) {
    if (!_active) return 0;
    // The body may have run out of rows before reaching the full cap.
    // Start a downward drag at the visible edge, skipping unused capacity.
    final before = down > 0 ? math.min(_visible, _value) : _value;
    final after = (before - down).clamp(_low, _full);
    if (after != before) {
      _visible = after;
      _pixels.value = after;
    }
    return before - after;
  }

  void release(BuildContext context, double velocity, double threshold) {
    if (!_two) return;
    final up = velocity.abs() > threshold
        ? velocity < 0
        : _value > (_low + _full) / 2;
    snap(context, up, velocity: -velocity);
  }

  void snap(BuildContext context, bool up, {double velocity = 0}) {
    if (!_two) return;
    _atFull = up;
    expanded.value = up;
    final target = up ? _full : _low;
    if (_pixels.value == target) {
      _pixels.stop();
      return;
    }
    KSpring.animateTo(
      context,
      _pixels,
      target,
      KSpring.snappy,
      velocity: velocity,
    );
  }

  void dispose() {
    _pixels.dispose();
    expanded.dispose();
  }
}

typedef _Geometry = ({
  Size window,
  double ceiling,
  double minimum,
  bool keepHeight,
});

/// Measures natural content and, when necessary, lays it out again at its
/// initial stop in the very same frame.
class KSheetExtent extends SingleChildRenderObjectWidget {
  const KSheetExtent({
    super.key,
    required this.ceiling,
    required this.keepHeight,
    required this.draggable,
    required this.keyboard,
    required super.child,
  });

  final double? ceiling;
  final bool keepHeight;
  final bool draggable;

  /// Part of the content's bottom padding the keyboard takes.
  final double keyboard;

  _Geometry _geometry(BuildContext context) => (
    window: MediaQuery.sizeOf(context),
    keepHeight: keepHeight,
    ceiling: ceiling ?? double.infinity,
    minimum: 24 + MediaQuery.textScalerOf(context).scale(304),
  );

  bool _locked(BuildContext context) =>
      !draggable || KBusyModalScope.of(context);

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderSheetExtent(KSheetExtentScope.of(context)!, _geometry(context))
        ..locked = _locked(context)
        ..keyboard = keyboard;

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) {
    (renderObject as _RenderSheetExtent)
      ..locked = _locked(context)
      ..keyboard = keyboard
      ..geometry = _geometry(context);
  }
}

class _RenderSheetExtent extends RenderProxyBox {
  _RenderSheetExtent(this.controller, this._geometry);

  final KSheetExtentController controller;
  _Geometry _geometry;
  bool _long = false;
  bool _reset = true;
  double? _previous;
  double _floor = 0;
  bool _pending = false;

  /// Long content that cannot be dragged opens at the full stop. Turning
  /// locked later keeps the current stop.
  bool locked = false;

  double _keyboard = 0;
  set keyboard(double value) {
    if (_keyboard == value) return;
    _keyboard = value;
    markNeedsLayout();
  }

  set geometry(_Geometry value) {
    if (_geometry == value) return;
    if (_geometry.window != value.window ||
        _geometry.keepHeight != value.keepHeight) {
      _floor = 0;
      _previous = null;
      controller._longRange = null;
    }
    _geometry = value;
    _reset = true;
    markNeedsLayout();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    controller._pixels.addListener(markNeedsLayout);
    controller._remeasure = () {
      _long = false;
      markNeedsLayout();
    };
  }

  @override
  void detach() {
    controller._deferred = null;
    controller._remeasure = null;
    controller._pixels.removeListener(markNeedsLayout);
    super.detach();
  }

  double _measure(double cap) {
    child!.layout(
      // The floor records content without the keyboard padding. Keep that
      // content height while typing, up to the available space.
      constraints.copyWith(
        minHeight: math.min(cap, _floor + _keyboard),
        maxHeight: cap,
      ),
      parentUsesSize: true,
    );
    return child!.size.height;
  }

  @override
  void performLayout() {
    final c = controller;
    final g = _geometry;
    // The route SafeArea already removed the status bar from constraints.
    final full = math.max(0.0, math.min(g.ceiling, constraints.maxHeight - 32));
    final low = g.window.height * .60;
    // Content up to the low stop is shown whole; longer opens at the low stop.
    final fit = math.min(full, low);
    final single = low < g.minimum || low >= full;
    final typing = _keyboard > 0;
    c._deferred = null;
    if (!_long && !typing) {
      // Probe just past the inclusive 60% boundary.
      final measured = _measure(math.min(full, fit + precisionErrorTolerance));
      if (measured > fit || measured == full) {
        if (c._held && _previous != null) {
          c._deferred = markNeedsLayout;
          _measure(math.min(full, _previous!));
        } else {
          _long = true;
          c._atFull =
              locked || (_previous == null ? c._atFull : _previous! > low);
          _reset = true;
        }
      }
    }
    if (_reset || c._full != full) {
      c._full = full;
      c._low = math.min(low, full);
      c._pixels.removeListener(markNeedsLayout);
      c._pixels.value = single || c._atFull ? full : low;
      c._pixels.addListener(markNeedsLayout);
      _reset = false;
    }
    // The sheet rises with the keyboard, up to the full stop.
    if (typing) {
      _measure(_long ? math.min(full, c._value + _keyboard) : full);
    } else if (_long) {
      _measure(c._value);
    }
    size = child!.size;
    // Content that shrinks under the finger waits for the release.
    final held = _previous;
    if (c._held && !typing && held != null && size.height < held) {
      size = constraints.constrain(
        Size(size.width, _long ? math.min(held, c._value) : held),
      );
      c._deferred = markNeedsLayout;
    }
    c._visible = size.height;
    c._fit = fit;
    if (!typing) {
      // Short again: the next growth is measured from scratch.
      if (size.height < c._low) _long = false;
      _previous = size.height;
      if (g.keepHeight && c._deferred == null) {
        _floor = math.max(_floor, size.height);
      }
    }
    c._two = _long && !single;
    c._active = c._two && !typing;
    final expanded = c._active ? c._atFull : null;
    if (!_pending && c.expanded.value != expanded) {
      _pending = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _pending = false;
        if (attached) c.expanded.value = c._active ? c._atFull : null;
      });
    }
  }
}
