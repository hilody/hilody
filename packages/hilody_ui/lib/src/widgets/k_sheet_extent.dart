import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

/// Carries the finger state from the drag coordinator to the height rule.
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

/// While a finger is down the sheet does not shrink under it.
class KSheetExtentController {
  bool _held = false;
  VoidCallback? _deferred;

  void hold() => _held = true;

  void unhold() {
    _held = false;
    _deferred?.call();
  }
}

typedef _Geometry = ({
  Size window,
  double ceiling,
  double minimum,
  bool keepHeight,
});

/// The one height rule of a fitted sheet: as tall as its content, at most
/// 75 % of the window. A window too low for 75 % to hold the grip, header,
/// three rows and footer uses the full height instead.
class KSheetExtent extends SingleChildRenderObjectWidget {
  const KSheetExtent({
    super.key,
    required this.ceiling,
    required this.keepHeight,
    required this.keyboard,
    required super.child,
  });

  final double? ceiling;
  final bool keepHeight;

  /// Part of the content's bottom padding the keyboard takes.
  final double keyboard;

  _Geometry _geometry(BuildContext context) => (
    window: MediaQuery.sizeOf(context),
    keepHeight: keepHeight,
    ceiling: ceiling ?? double.infinity,
    minimum: 24 + MediaQuery.textScalerOf(context).scale(304),
  );

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderSheetExtent(KSheetExtentScope.of(context)!, _geometry(context))
        ..keyboard = keyboard;

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) {
    (renderObject as _RenderSheetExtent)
      ..keyboard = keyboard
      ..geometry = _geometry(context);
  }
}

class _RenderSheetExtent extends RenderProxyBox {
  _RenderSheetExtent(this.controller, this._geometry);

  final KSheetExtentController controller;
  _Geometry _geometry;
  double? _previous;
  double _floor = 0;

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
    }
    _geometry = value;
    markNeedsLayout();
  }

  @override
  void detach() {
    controller._deferred = null;
    super.detach();
  }

  @override
  void performLayout() {
    final c = controller;
    final g = _geometry;
    // The route SafeArea already removed the status bar from constraints.
    final full = math.max(0.0, math.min(g.ceiling, constraints.maxHeight - 32));
    final share = g.window.height * .75;
    final limit = share < g.minimum ? full : math.min(share, full);
    final typing = _keyboard > 0;
    // The keyboard lifts the sheet past the limit, up to the full height.
    final cap = typing ? math.min(full, limit + _keyboard) : limit;
    c._deferred = null;
    child!.layout(
      // The floor records content without the keyboard padding. Keep that
      // content height while typing, up to the available space.
      constraints.copyWith(
        minHeight: math.min(cap, _floor + _keyboard),
        maxHeight: cap,
      ),
      parentUsesSize: true,
    );
    size = child!.size;
    // Content that shrinks under the finger waits for the release.
    final held = _previous;
    if (c._held && !typing && held != null && size.height < held) {
      size = constraints.constrain(Size(size.width, math.min(held, limit)));
      c._deferred = markNeedsLayout;
    }
    if (!typing) {
      _previous = size.height;
      if (g.keepHeight && c._deferred == null) {
        _floor = math.max(_floor, size.height);
      }
    }
  }
}
