import 'package:material_ui/material_ui.dart';

import '../tokens/k_modal.dart';

/// Marker implemented by [KStackedSheetRoute] so [KDesktopDialogStackMixin]
/// recognizes an active mobile sheet surface without a circular import.
abstract interface class KModalSheetSurface {}

/// Shared state for centred desktop modal routes that participate in Type B
/// dialog-over-dialog stacking:
///
/// - **One shared scrim:** only the bottom-most dialog draws [KModalScrim.dim];
///   any stacked dialog above it draws [KModalScrim.none] while remaining
///   barrier-dismissible.
/// - **Parent stays centred:** while covered by a stacked child dialog, the
///   parent scales around its centre to [KModal.dialogRecedeScale] (0.95),
///   shifts its surface fill to [KModal.dialogRecedeSurface]
///   (`surfaceContainerHighest`), fades its interior content to
///   [KModal.dialogRecedeOpacity] (0.55), and excludes pointer hits, focus and
///   semantics.
/// - **Focus return:** closing the child dialog restores focus to the control
///   inside the parent that held focus before it was covered.
mixin KDesktopDialogStackMixin<T> on ModalRoute<T> {
  KDesktopDialogStackMixin<dynamic>? _prevDialog;
  ModalRoute<dynamic>? _prevBackdrop;
  ModalRoute<dynamic>? _nextDialog;
  KDesktopDialogStackMixin<dynamic>? _replacingDialog;
  KDesktopDialogStackMixin<dynamic>? _replacingDialogOwner;
  double _replaceDialogBaseRecede = 1.0;
  double? _replaceDialogReverseScale;

  Animation<double>? _listenedDialogNext;
  Animation<double>? _listenedDialogReplacement;
  Animation<double>? _listenedDialogPrev;
  bool _lastLiveHasDialogBelow = false;
  // Set when the route below left with this one: the next one down does not
  // tell what is behind this card.
  bool _backdropLeft = false;
  bool _dialogDisposed = false;

  final _DialogSignal _dialogVisualChange = _DialogSignal();

  /// Fires whenever this route's stacking state (recede progress, coverage, or
  /// presence of a desktop dialog underneath) changes.
  Listenable get dialogVisualChange => _dialogVisualChange;

  /// Whether this route is currently presenting a centred desktop dialog card
  /// (false for mobile bottom sheets and full-screen overlay pages).
  bool get isDesktopDialogSurface;

  // A picker opened as a dialog keeps its card when the window narrows.
  bool get ownsDialogCard =>
      isDesktopDialogSurface || this is RawDialogRoute<dynamic>;

  /// True once this route was taken away without an exit animation: its scrim
  /// is gone at once, so a modal still closing above it takes the scrim back.
  bool get vanished => false;

  bool get _isSelfLeaving {
    final status = animation?.status;
    return status == AnimationStatus.reverse ||
        status == AnimationStatus.dismissed;
  }

  // Null once the route below is gone or on its way out.
  bool? get _liveHasDesktopDialogBelow {
    final prev = _prevBackdrop;
    if (prev == null || !prev.isActive) return null;
    final status = prev.animation?.status;
    if (status == AnimationStatus.reverse ||
        status == AnimationStatus.dismissed) {
      return null;
    }
    return (prev is KDesktopDialogStackMixin<dynamic> && prev.ownsDialogCard) ||
        prev is KModalSheetSurface;
  }

  static bool _isModalOverlayChild(Route<dynamic>? route) {
    if (route is KDesktopDialogStackMixin<dynamic>) {
      return route.ownsDialogCard || route is KModalSheetSurface;
    }
    return route is KModalSheetSurface;
  }

  /// True when an active, non-popping centred desktop dialog sits directly
  /// below this route, so this route must use a transparent barrier
  /// ([KModalScrim.none]) to avoid stacking a second dark scrim.
  ///
  /// While both routes leave together this one keeps the barrier state it had,
  /// so the scrim never doubles mid-exit. A surviving child still promotes to
  /// own the scrim when its parent alone is removed, and a leaving child still
  /// follows a surviving parent that changes shape on a resize.
  bool get hasDesktopDialogBelow {
    final live = _liveHasDesktopDialogBelow;
    if (_isSelfLeaving && (live == null || _backdropLeft)) {
      return _lastLiveHasDialogBelow;
    }
    _lastLiveHasDialogBelow = live ?? false;
    return _lastLiveHasDialogBelow;
  }

  /// True while a stacked child desktop dialog covers this route.
  bool get isCoveredByDesktopDialog =>
      ownsDialogCard &&
      (_nextDialog != null || _replacingDialog != null) &&
      !isCurrent;

  /// Progress in `[0, 1]` of the stacked child desktop dialog above this route.
  double get dialogRecedeProgress {
    if (!ownsDialogCard) return 0.0;
    final rep = _replacingDialog;
    if (rep != null) {
      final p = (rep.animation?.value ?? 1.0).clamp(0.0, 1.0);
      final rev = _replaceDialogReverseScale;
      if (rev != null) return (rev * p).clamp(0.0, 1.0);
      return (_replaceDialogBaseRecede + (1.0 - _replaceDialogBaseRecede) * p)
          .clamp(0.0, 1.0);
    }
    final next = _nextDialog;
    if (next == null) return 0.0;
    return (next.animation?.value ?? 0.0).clamp(0.0, 1.0);
  }

  /// Call when [isDesktopDialogSurface] may have changed (for example on a
  /// viewport resize across the desktop breakpoint).
  void notifyDesktopDialogSurfaceChanged() {
    if (_dialogDisposed) return;
    _dialogVisualChange.ping();
    _prevDialog?._dialogVisualChange.ping();
    final next = _nextDialog;
    // A closed dialog stays in [_nextDialog] until the route above changes.
    if (next is KDesktopDialogStackMixin<dynamic> && !next._dialogDisposed) {
      next._dialogVisualChange.ping();
    }
  }

  void _onDialogAnimTick() {
    if (_dialogDisposed) return;
    _dialogVisualChange.ping();
  }

  void _onDialogReplacementStatus(AnimationStatus status) {
    if (_dialogDisposed) return;
    if (status == AnimationStatus.completed ||
        status == AnimationStatus.dismissed) {
      _detachDialogReplacement();
      _syncDialogListeners();
      _dialogVisualChange.ping();
    }
  }

  void _onDialogPrevStatus(AnimationStatus status) {
    if (_dialogDisposed) return;
    _dialogVisualChange.ping();
  }

  void _syncDialogListeners() {
    if (_dialogDisposed) return;
    final wantedNext = _nextDialog?.animation;
    if (!identical(_listenedDialogNext, wantedNext)) {
      _listenedDialogNext?.removeListener(_onDialogAnimTick);
      _listenedDialogNext = wantedNext;
      _listenedDialogNext?.addListener(_onDialogAnimTick);
    }

    final wantedRep = _replacingDialog?.animation;
    if (!identical(_listenedDialogReplacement, wantedRep)) {
      _listenedDialogReplacement?.removeListener(_onDialogAnimTick);
      _listenedDialogReplacement?.removeStatusListener(
        _onDialogReplacementStatus,
      );
      _listenedDialogReplacement = wantedRep;
      _listenedDialogReplacement?.addListener(_onDialogAnimTick);
      _listenedDialogReplacement?.addStatusListener(_onDialogReplacementStatus);
    }

    final wantedPrev = _prevBackdrop?.animation;
    if (!identical(_listenedDialogPrev, wantedPrev)) {
      _listenedDialogPrev?.removeStatusListener(_onDialogPrevStatus);
      _listenedDialogPrev = wantedPrev;
      _listenedDialogPrev?.addStatusListener(_onDialogPrevStatus);
    }
  }

  void _beginDialogReplacement(KDesktopDialogStackMixin<dynamic> replacement) {
    if (_dialogDisposed || identical(_replacingDialog, replacement)) return;
    if (replacement.animation?.status == AnimationStatus.completed) return;
    _replaceDialogBaseRecede = dialogRecedeProgress;
    _replaceDialogReverseScale = null;
    _replacingDialog?._replacingDialogOwner = null;
    _replacingDialog = replacement;
    replacement._replacingDialogOwner = this;
    _syncDialogListeners();
    _dialogVisualChange.ping();
  }

  void _detachDialogReplacement() {
    final rep = _replacingDialog;
    if (rep != null && identical(rep._replacingDialogOwner, this)) {
      rep._replacingDialogOwner = null;
    }
    _replacingDialog = null;
    _replaceDialogReverseScale = null;
  }

  /// Invoke from [ModalRoute.didChangePrevious].
  void handleDialogDidChangePrevious(Route<dynamic>? previousRoute) {
    if (_dialogDisposed) return;
    final leaver = _prevBackdrop;
    _prevDialog = previousRoute is KDesktopDialogStackMixin<dynamic>
        ? previousRoute
        : null;
    _prevBackdrop =
        (previousRoute is KDesktopDialogStackMixin<dynamic> ||
            previousRoute is KModalSheetSurface)
        ? previousRoute as ModalRoute<dynamic>
        : null;
    if (_isSelfLeaving) {
      _backdropLeft = true;
      if (leaver is KDesktopDialogStackMixin<dynamic> && leaver.vanished) {
        // What it borrowed its own scrim from may still be there.
        _lastLiveHasDialogBelow = leaver.hasDesktopDialogBelow;
      }
    } else {
      _lastLiveHasDialogBelow = _liveHasDesktopDialogBelow ?? false;
    }
    _syncDialogListeners();
    _dialogVisualChange.ping();
  }

  /// Invoke from [ModalRoute.didChangeNext].
  void handleDialogDidChangeNext(Route<dynamic>? nextRoute) {
    if (_dialogDisposed) return;
    if (_isModalOverlayChild(nextRoute)) {
      final modalNext = nextRoute! as ModalRoute<dynamic>;
      final dialogNext = nextRoute is KDesktopDialogStackMixin<dynamic>
          ? nextRoute
          : null;
      if (dialogNext != null && identical(_replacingDialog, dialogNext)) {
        _nextDialog = dialogNext;
        if (dialogNext.animation?.status == AnimationStatus.completed) {
          _detachDialogReplacement();
        }
      } else if (!identical(_nextDialog, modalNext)) {
        if (dialogNext != null && dialogRecedeProgress > 0.0) {
          _beginDialogReplacement(dialogNext);
        } else {
          _detachDialogReplacement();
        }
        _nextDialog = modalNext;
      } else {
        _detachDialogReplacement();
      }
    } else {
      _nextDialog = null;
      _detachDialogReplacement();
    }
    _syncDialogListeners();
    _dialogVisualChange.ping();
  }

  /// Invoke from [ModalRoute.didPopNext].
  void handleDialogDidPopNext(Route<dynamic> nextRoute) {
    if (_dialogDisposed) return;
    if (identical(_replacingDialog, nextRoute)) {
      final p = (_replacingDialog!.animation?.value ?? 0.0).clamp(0.0, 1.0);
      if (p > 0.0) {
        _replaceDialogReverseScale = dialogRecedeProgress / p;
      } else {
        _detachDialogReplacement();
      }
      if (_isModalOverlayChild(nextRoute)) {
        _nextDialog = nextRoute as ModalRoute<dynamic>;
      }
    }
    _syncDialogListeners();
    _dialogVisualChange.ping();
  }

  /// Invoke from [ModalRoute.dispose].
  void handleDialogDispose() {
    _dialogDisposed = true;
    _listenedDialogNext?.removeListener(_onDialogAnimTick);
    _listenedDialogReplacement?.removeListener(_onDialogAnimTick);
    _listenedDialogReplacement?.removeStatusListener(
      _onDialogReplacementStatus,
    );
    _listenedDialogPrev?.removeStatusListener(_onDialogPrevStatus);
    _listenedDialogNext = null;
    _listenedDialogReplacement = null;
    _listenedDialogPrev = null;
    _detachDialogReplacement();
    if (identical(_replacingDialogOwner?._replacingDialog, this)) {
      _replacingDialogOwner!._replacingDialog = null;
    }
    _replacingDialogOwner = null;
    _prevDialog = null;
    _prevBackdrop = null;
    _nextDialog = null;
    _dialogVisualChange.dispose();
  }
}

class _DialogSignal extends ChangeNotifier {
  void ping() => notifyListeners();
}

/// Exposes the Type B desktop dialog recede progress (`0`..`1`) to card
/// surfaces so they blend their background fill toward
/// [KModal.dialogRecedeSurface] (`surfaceContainerHighest`) and dim their
/// interior content to [KModal.dialogRecedeOpacity] (`0.55`).
class KDialogRecedeScope extends InheritedWidget {
  const KDialogRecedeScope({
    super.key,
    required this.progress,
    required super.child,
  });

  final double progress;

  static double progressOf(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<KDialogRecedeScope>()
          ?.progress ??
      0.0;

  static double contentOpacityOf(BuildContext context) {
    final t = progressOf(context);
    return (1.0 - (1.0 - KModal.dialogRecedeOpacity) * t).clamp(0.0, 1.0);
  }

  static Color surfaceColorOf(BuildContext context, {Color? base}) {
    final scheme = Theme.of(context).colorScheme;
    final from = base ?? scheme.surfaceContainerHigh;
    final t = progressOf(context);
    if (t <= 0) return from;
    return Color.lerp(from, KModal.dialogRecedeSurface(scheme), t)!;
  }

  @override
  bool updateShouldNotify(KDialogRecedeScope oldWidget) =>
      progress != oldWidget.progress;
}

/// Applies Type B desktop recede (centred scale to [KModal.dialogRecedeScale],
/// blocked pointer/focus/semantics, and [KDialogRecedeScope]) to a desktop
/// dialog card, and restores focus to the opener control once uncovered.
class KDesktopDialogRecedeHost extends StatefulWidget {
  const KDesktopDialogRecedeHost({
    super.key,
    required this.route,
    required this.child,
  });

  final KDesktopDialogStackMixin<dynamic> route;
  final Widget child;

  @override
  State<KDesktopDialogRecedeHost> createState() =>
      _KDesktopDialogRecedeHostState();
}

/// Remembers the opener while a modal is covered. A focus target chosen
/// explicitly by the user or route during dismissal takes precedence.
mixin KModalRecedeFocus<T extends StatefulWidget> on State<T> {
  bool get isModalCovered;
  bool get isModalCurrent;

  FocusNode? _savedFocus;
  bool _wasCovered = false;

  void rememberInitialCoverage() {
    _wasCovered = isModalCovered;
  }

  @override
  void dispose() {
    _savedFocus = null;
    super.dispose();
  }

  bool _isInsideScope(FocusNode node, FocusScopeNode scope) {
    FocusNode? cur = node;
    while (cur != null) {
      if (identical(cur, scope)) return true;
      cur = cur.parent;
    }
    return false;
  }

  void onModalVisualChange() {
    if (!mounted) return;
    final scope = FocusScope.of(context);
    final covered = isModalCovered;
    if (covered && !_wasCovered) {
      final primary = FocusManager.instance.primaryFocus;
      if (primary != null &&
          !identical(primary, scope) &&
          _isInsideScope(primary, scope)) {
        _savedFocus = primary;
      }
    } else if (!covered && _wasCovered) {
      final saved = _savedFocus;
      _savedFocus = null;
      if (saved != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || isModalCovered || !isModalCurrent) {
            return;
          }
          final currentScope = FocusScope.of(context);
          final current = FocusManager.instance.primaryFocus;
          final alreadyInRoute =
              current != null &&
              !identical(current, currentScope) &&
              _isInsideScope(current, currentScope);
          if (!alreadyInRoute &&
              saved.context?.mounted == true &&
              saved.canRequestFocus) {
            saved.requestFocus();
          }
        });
      }
    }
    _wasCovered = covered;
    setState(() {});
  }
}

class _KDesktopDialogRecedeHostState extends State<KDesktopDialogRecedeHost>
    with KModalRecedeFocus<KDesktopDialogRecedeHost> {
  @override
  bool get isModalCovered => widget.route.isCoveredByDesktopDialog;

  @override
  bool get isModalCurrent => widget.route.isCurrent;

  @override
  void initState() {
    super.initState();
    widget.route.dialogVisualChange.addListener(onModalVisualChange);
  }

  @override
  void didUpdateWidget(KDesktopDialogRecedeHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.route, widget.route)) {
      oldWidget.route.dialogVisualChange.removeListener(onModalVisualChange);
      widget.route.dialogVisualChange.addListener(onModalVisualChange);
    }
  }

  @override
  void dispose() {
    widget.route.dialogVisualChange.removeListener(onModalVisualChange);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.route.dialogRecedeProgress;
    final covered = widget.route.isCoveredByDesktopDialog;
    final scale = 1.0 - (1.0 - KModal.dialogRecedeScale) * t;
    return KDialogRecedeScope(
      progress: t,
      child: ExcludeSemantics(
        excluding: covered,
        child: ExcludeFocus(
          excluding: covered,
          child: IgnorePointer(
            ignoring: covered,
            child: Transform.scale(
              scale: scale,
              alignment: Alignment.center,
              child: widget.child,
            ),
          ),
        ),
      ),
    );
  }
}

// TransitionRoute and WidgetsBindingObserver have incompatible back gestures.
class KModalMetricsObserver with WidgetsBindingObserver {
  KModalMetricsObserver(this.onChange);
  final VoidCallback onChange;

  @override
  void didChangeMetrics() => onChange();
}
