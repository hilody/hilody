part of 'k_floating_pill.dart';

/// Timers, taps and keys; [KPillMover] does the geometry.
class _KFloatingPillState extends State<KFloatingPill>
    with SingleTickerProviderStateMixin {
  late final _mover = KPillMover(
    vsync: this,
    side: widget.side,
    height: widget.height,
  );
  bool _focused = false;
  int _fingers = 0;
  Timer? _idle;
  KPillRecognizer? _recognizer;

  bool get _keyboardInUse =>
      FocusManager.instance.highlightMode == FocusHighlightMode.traditional;

  @override
  void initState() {
    super.initState();
    _mover.floor = widget.floor?.value;
    widget.floor?.addListener(_onFloor);
    widget.controller?._pill = this;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _mover.media = MediaQuery.of(context);
    if (_idle == null) _restartIdle();
  }

  @override
  void didUpdateWidget(KFloatingPill oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.controller != oldWidget.controller) {
      if (oldWidget.controller?._pill == this) {
        oldWidget.controller!._pill = null;
      }
      widget.controller?._pill = this;
    }
    if (widget.side != oldWidget.side) _mover.side = widget.side;
    if (widget.height != oldWidget.height) _mover.height = widget.height;
    if (widget.floor != oldWidget.floor) {
      oldWidget.floor?.removeListener(_onFloor);
      widget.floor?.addListener(_onFloor);
    }
    if (!widget.hidden) _mover.floor = widget.floor?.value;
    if (widget.hidden && !oldWidget.hidden) _recognizer?.cancel();
    if (widget.hidden != oldWidget.hidden ||
        widget.hideAfter != oldWidget.hideAfter) {
      _restartIdle();
    }
  }

  @override
  void dispose() {
    if (widget.controller?._pill == this) widget.controller!._pill = null;
    widget.floor?.removeListener(_onFloor);
    _idle?.cancel();
    _mover.dispose();
    super.dispose();
  }

  void _onFloor() {
    final floor = widget.floor!.value;
    // Hidden, "no floor" may only mean that the page under it is covered.
    if (widget.hidden && floor == null) return;
    _mover.floor = floor;
    _mover.retarget(animate: !widget.hidden);
  }

  void _restartIdle() {
    _idle?.cancel();
    final after = widget.hideAfter;
    _idle = after == null || widget.hidden ? null : Timer(after, _tuck);
  }

  void _tuck() {
    if (_fingers > 0 ||
        _focused && _keyboardInUse ||
        _mover.media.accessibleNavigation) {
      _restartIdle();
      return;
    }
    _tuckNow();
  }

  void _tuckNow() {
    if (!_mover.tucked) {
      setState(() => _mover.tucked = true);
      widget.onTucked?.call(true);
    }
    _mover.settle();
  }

  void _wake({bool animate = true}) {
    if (_mover.tucked) {
      setState(() => _mover.tucked = false);
      widget.onTucked?.call(false);
    }
    _mover.settle(animate: animate);
    _restartIdle();
  }

  void _command({required bool tuck, bool animate = true}) {
    if (_mover.held) return;
    if (tuck) {
      _idle?.cancel();
      _tuckNow();
    } else {
      // Told from outside, it takes the floor there is now, also "none".
      _mover.floor = widget.floor?.value;
      _wake(animate: animate);
    }
  }

  void _hold() {
    HapticFeedback.selectionClick();
    _mover.settle();
    widget.onCoverHold();
  }

  void _drag(Offset total) {
    final first = !_mover.dragging;
    _mover.drag(total);
    if (first) setState(() {});
  }

  void _dragEnd(Offset velocity) {
    final tucked = _mover.tucked;
    setState(() => _mover.release(velocity));
    if (_mover.tucked != tucked) widget.onTucked?.call(_mover.tucked);
    widget.onPlaced(_mover.side, _mover.height!);
    _mover.settle(velocity: _mover.tucked ? Offset.zero : velocity);
  }

  void _tap(Offset position) {
    _mover.letGo();
    if (_mover.tucked) {
      _wake();
      return;
    }
    _mover.settle();
    // The buttons answer for themselves.
    if (_onCover(position)) widget.onCoverTap();
  }

  static bool _onCover(Offset local) =>
      local.dx < KPillGeometry.cover + 2 * KPillGeometry.end;

  void _cancelled() {
    _mover.letGo();
    if (_mover.dragging) setState(() => _mover.dragging = false);
    _mover.settle();
  }

  void _setUp(KPillRecognizer recognizer) {
    _recognizer = recognizer
      ..leavesDrag = _inSystemEdge
      ..holdable = ((event) => !_mover.tucked && _onCover(event.localPosition))
      ..onDown = _mover.catchAt
      ..onDrag = _drag
      ..onDragEnd = _dragEnd
      ..onTap = _tap
      ..onHold = () {
        _mover.letGo();
        _hold();
      }
      ..onCancel = _cancelled;
  }

  void _fingerDown() {
    _fingers++;
    _idle?.cancel();
  }

  void _fingerUp() {
    _fingers--;
    // The finger may lift after what it did took the pill away.
    if (_fingers == 0 && mounted) _restartIdle();
  }

  @override
  Widget build(BuildContext context) {
    final tucked = _mover.tucked;
    const extra = KPillGeometry.tuckedReach;
    final reach = EdgeInsets.only(
      left: tucked && _mover.side == KPillSide.right ? extra : 0,
      right: tucked && _mover.side == KPillSide.left ? extra : 0,
    );
    // Built here, not per move: a drag only moves and resizes the box.
    final input = KPillInput(
      semanticLabel: widget.semanticLabel,
      reach: reach,
      onFocusChange: _focusChange,
      onKeyEvent: _key,
      onFingerDown: _fingerDown,
      onFingerUp: _fingerUp,
      setUp: _setUp,
      child: RepaintBoundary(
        child: KPillFace(
          cover: widget.cover,
          actions: widget.actions,
          tint: widget.tint,
          tucked: tucked,
          coverLabel: tucked ? widget.tuckedLabel : widget.coverLabel,
          coverHoldLabel: widget.coverHoldLabel,
          onCoverTap: tucked ? _wake : widget.onCoverTap,
          onCoverHold: widget.onCoverHold,
        ),
      ),
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        _mover
          ..area = constraints.biggest
          ..actions = widget.actions.length;
        if (_mover.box.value == null) {
          _mover.place();
        } else {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _mover.retarget(animate: !widget.hidden);
          });
        }
        return KPillPlace(
          box: _mover.box,
          reach: reach,
          hidden: widget.hidden,
          instant: widget.instant,
          opacity: tucked && !_mover.dragging ? widget.hiddenOpacity : 1,
          child: input,
        );
      },
    );
  }
}
