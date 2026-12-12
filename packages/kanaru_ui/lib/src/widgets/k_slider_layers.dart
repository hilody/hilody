part of 'k_slider.dart';

/// Pointer drag state and the picture with its gesture layer.
extension _KSliderLayers on _KSliderState {
  void _begin() {
    _finger = _shown;
    _moved = false;
  }

  void _emit(double raw) {
    final onChanged = widget.onChanged;
    if (onChanged == null) return;
    final v = _snap(raw);
    _moved = true;
    if (v == _finger) return;
    _update(() => _finger = v);
    onChanged(v);
  }

  void _end() {
    final v = _finger;
    final commit = _moved && _enabled;
    if (mounted) _update(() => _finger = null);
    if (v != null && commit) widget.onCommitted?.call(v);
    _moved = false;
  }

  double _fromX(double x) {
    final t = ((x - _pad) / math.max(_width - 2 * _pad, 1)).clamp(0.0, 1.0);
    return widget.min + t * _range;
  }

  /// Touch height of a regular slider (48 dp). A compact one (a bar) fills the
  /// height its parent gives, at least [_compactTouchHeight].
  static const double _touchHeight = 48;
  static const double _compactTouchHeight = 24;

  Widget _slider(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final r = _pad;
    final custom = widget.drag != KSliderDrag.normal;
    final slider = SliderTheme(
      data: SliderTheme.of(context).copyWith(
        trackHeight: 4,
        thumbShape: RoundSliderThumbShape(
          enabledThumbRadius: r,
          disabledThumbRadius: r,
        ),
        overlayShape: SliderComponentShape.noOverlay,
        // Steps are snapped, never drawn as dots.
        tickMarkShape: SliderTickMarkShape.noTickMark,
        activeTrackColor: scheme.primary,
        inactiveTrackColor: scheme.secondaryContainer,
        thumbColor: scheme.primary,
      ),
      child: Slider(
        focusNode: _node,
        autofocus: widget.autofocus,
        value: _shown,
        min: widget.min,
        max: widget.max,
        divisions: widget.divisions,
        semanticFormatterCallback: _text,
        // Custom drags own the pointer; the SDK slider only draws.
        onChanged: !_enabled
            ? null
            : custom
            ? (_) {}
            : (v) {
                _moved = true;
                _update(() => _finger = v);
                widget.onChanged!(v);
              },
        onChangeStart: custom ? null : (_) => _begin(),
        onChangeEnd: custom ? null : (_) => _end(),
      ),
    );
    final compact = widget.density == KSliderDensity.compact;
    BoxConstraints box() => BoxConstraints(
      minHeight: compact ? _compactTouchHeight : _touchHeight,
      maxHeight: compact ? double.infinity : _touchHeight,
    );
    // The ring hugs the painted track, centred in the press area.
    Widget ring(Widget child) => Center(
      child: KFocusRing(
        focused: _tracker.keyboardFocus(dragging: _finger != null),
        radius: KRadius.sm,
        child: child,
      ),
    );
    if (!custom) {
      // The SDK slider ignores a minimum height when the parent's is
      // unbounded, so the box is sized here.
      Widget sized(Widget child) => compact
          ? LayoutBuilder(
              builder: (context, c) => SizedBox(
                height: c.hasBoundedHeight
                    ? math.max(c.maxHeight, _compactTouchHeight)
                    : _compactTouchHeight,
                child: child,
              ),
            )
          : SizedBox(height: _touchHeight, child: child);
      return sized(
        Stack(
          fit: StackFit.passthrough,
          children: [
            slider,
            Positioned.fill(
              child: IgnorePointer(
                child: ring(SizedBox(height: 2 * r, width: double.infinity)),
              ),
            ),
          ],
        ),
      );
    }
    // The press area and the cursor cover the whole box; the picture is the
    // painted track only.
    final layer = MouseRegion(
      cursor: _enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      child: ConstrainedBox(
        constraints: box(),
        child: ring(
          IgnorePointer(
            child: SizedBox(height: 2 * r, child: slider),
          ),
        ),
      ),
    );
    // A locked slider claims nothing: a sheet or page moves from it.
    if (!_enabled) return layer;
    return switch (widget.drag) {
      KSliderDrag.normal => layer,
      KSliderDrag.exclusive => RawGestureDetector(
        behavior: HitTestBehavior.opaque,
        gestures: {
          KClaimingPointerRecognizer:
              GestureRecognizerFactoryWithHandlers<KClaimingPointerRecognizer>(
                () => KClaimingPointerRecognizer(
                  onDown: (p) {
                    if (!_enabled) return;
                    _begin();
                    _emit(_fromX(p.dx));
                  },
                  onMove: (p) => _emit(_fromX(p.dx)),
                  onEnd: _end,
                ),
                (_) {},
              ),
        },
        child: layer,
      ),
      KSliderDrag.relativeSideways => RawGestureDetector(
        behavior: HitTestBehavior.opaque,
        gestures: {
          KSidewaysDragRecognizer:
              GestureRecognizerFactoryWithHandlers<KSidewaysDragRecognizer>(
                KSidewaysDragRecognizer.new,
                (r) {
                  r
                    ..gestureSettings = MediaQuery.maybeGestureSettingsOf(
                      context,
                    )
                    ..dragStartBehavior = DragStartBehavior.start
                    // A tap with some jitter is not a drag.
                    ..onlyAcceptDragOnThreshold = true
                    ..onStart = (_) {
                      _begin();
                      _base = _origin;
                      _dx = 0;
                    }
                    ..onUpdate = (d) {
                      if (_finger == null) return;
                      // Distances, not positions: with a second finger down the
                      // position belongs to the other one.
                      _dx += d.primaryDelta ?? d.delta.dx;
                      final perPx = _range / math.max(_width - 2 * _pad, 1);
                      _emit(_base + _dx * perPx);
                    }
                    ..onEnd = (_) {
                      _end();
                    }
                    ..onCancel = _end;
                },
              ),
        },
        child: layer,
      ),
    };
  }
}
