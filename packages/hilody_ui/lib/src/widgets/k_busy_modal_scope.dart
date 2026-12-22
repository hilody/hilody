import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';

/// Blocks closing a modal while [busy] is true: Back, Esc, scrim taps (via a
/// [PopEntry] registered with the enclosing [ModalRoute] and updated
/// synchronously when [busy] changes), and when [blockDrag] is true, vertical
/// drag-to-dismiss and `DraggableScrollableSheet` min-extent dismissal on a
/// bottom sheet (whose drag calls `Navigator.pop` directly).
///
/// `KSheetGrip` automatically disables its dismiss action while [busy] is true.
/// Close buttons (✕) and custom dismiss actions built by call sites are not
/// blocked automatically: they must read [of] to disable themselves or route
/// through `Navigator.maybePop`; calling `Navigator.pop` directly bypasses the
/// lock.
class KBusyModalScope extends StatefulWidget {
  const KBusyModalScope({
    super.key,
    required this.busy,
    required this.child,
    this.blockDrag = false,
  });

  final ValueListenable<bool> busy;
  final Widget child;

  /// Swallows vertical drags on non-scrollable areas and min-extent close
  /// notifications from `DraggableScrollableSheet` while [busy] is true,
  /// preventing a `BottomSheet` ancestor from dragging the route away.
  /// Scrollable children deeper in the tree still win the gesture arena.
  final bool blockDrag;

  /// True while an enclosing [KBusyModalScope] is busy; false when none
  /// exists or it is idle. Subscribes the caller to busy changes.
  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_KBusyModalData>()?.isBusy ??
      false;

  /// Like [of], but read now: true in the very frame [busy] turns true, before
  /// the rebuild. For gesture and key handlers; subscribes nothing.
  static bool isBusyNow(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_KBusyModalData>()?.state._locked ??
      false;

  @override
  State<KBusyModalScope> createState() => _KBusyModalScopeState();
}

class _KBusyModalScopeState extends State<KBusyModalScope> {
  ModalRoute<dynamic>? _route;
  bool _parentBusy = false;
  late final _BusyPopEntry _popEntry;

  bool get _locked => widget.busy.value || _parentBusy;

  @override
  void initState() {
    super.initState();
    _popEntry = _BusyPopEntry(!widget.busy.value);
    widget.busy.addListener(_onBusyChanged);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final nextRoute = ModalRoute.of(context);
    if (nextRoute != _route) {
      _route?.unregisterPopEntry(_popEntry);
      _route = nextRoute;
      _route?.registerPopEntry(_popEntry);
    }
    _parentBusy = KBusyModalScope.of(context);
    _syncCanPop();
  }

  @override
  void didUpdateWidget(KBusyModalScope oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.busy != widget.busy) {
      oldWidget.busy.removeListener(_onBusyChanged);
      widget.busy.addListener(_onBusyChanged);
    }
    _syncCanPop();
  }

  @override
  void dispose() {
    widget.busy.removeListener(_onBusyChanged);
    _route?.unregisterPopEntry(_popEntry);
    _popEntry.dispose();
    super.dispose();
  }

  void _syncCanPop() {
    _popEntry.canPopNotifier.value = !_locked;
  }

  void _onBusyChanged() {
    _syncCanPop();
    setState(() {});
  }

  bool _onDraggableNotification(DraggableScrollableNotification notification) =>
      _locked &&
      notification.shouldCloseOnMinExtent &&
      notification.extent <= notification.minExtent;

  @override
  Widget build(BuildContext context) {
    final locked = _locked;
    Widget body = _KBusyModalData(
      state: this,
      isBusy: locked,
      child: widget.child,
    );
    if (widget.blockDrag) {
      // Keep NotificationListener and GestureDetector mounted across busy
      // flips so child state is preserved; with null callbacks GestureDetector
      // registers no recognizers. BottomSheet's drag and min-extent handler
      // call Navigator.pop directly (bypassing PopEntry), so intercepting both
      // here blocks dismissal while deeper scrollables still scroll.
      body = NotificationListener<DraggableScrollableNotification>(
        onNotification: _onDraggableNotification,
        child: GestureDetector(
          behavior: locked
              ? HitTestBehavior.opaque
              : HitTestBehavior.deferToChild,
          onVerticalDragStart: locked ? (_) {} : null,
          onVerticalDragUpdate: locked ? (_) {} : null,
          onVerticalDragEnd: locked ? (_) {} : null,
          child: body,
        ),
      );
    }
    return body;
  }
}

class _BusyPopEntry extends PopEntry<Object?> {
  _BusyPopEntry(bool canPop) : canPopNotifier = ValueNotifier<bool>(canPop);

  @override
  final ValueNotifier<bool> canPopNotifier;

  @override
  void onPopInvokedWithResult(bool didPop, Object? result) {}

  void dispose() => canPopNotifier.dispose();
}

class _KBusyModalData extends InheritedWidget {
  const _KBusyModalData({
    required this.state,
    required this.isBusy,
    required super.child,
  });

  final _KBusyModalScopeState state;

  final bool isBusy;

  @override
  bool updateShouldNotify(_KBusyModalData oldWidget) =>
      isBusy != oldWidget.isBusy;
}
