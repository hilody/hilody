import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../media/domain/track_id.dart';

/// What the pages of one open "Dịch lời" modal share: the track, whether the
/// modal follows the playing song, and the routes it is made of (the modal
/// and the sub-pages stacked over it), so any page can close them all.
class TranslateModalControl {
  TranslateModalControl({
    required this.trackId,
    required this.followsPlaying,
    required this.navigator,
    this.beforeNavigate,
  });

  final TrackId trackId;
  final bool followsPlaying;
  final NavigatorState navigator;

  /// Runs before navigating out to settings / plugins so any enclosing overlay
  /// (such as Now Playing) closes first.
  final VoidCallback? beforeNavigate;

  final List<ModalRoute<Object?>> _routes = [];
  bool _closing = false;
  bool _closeParent = false;

  /// True when the modal ended due to navigation or a playing-track change and
  /// an enclosing menu underneath should also close.
  bool get closeParent => _closeParent;

  void _register(ModalRoute<Object?> route) {
    if (!_routes.contains(route)) _routes.add(route);
  }

  void _unregister(ModalRoute<Object?> route) => _routes.remove(route);

  /// Closes the sub-pages and the modal, the topmost first. False when it is
  /// already closing, so a caller never acts twice.
  bool closeAll({bool closeParent = false}) {
    if (_closing || !navigator.mounted) return false;
    _closing = true;
    if (closeParent) _closeParent = true;
    for (final route in _routes.reversed.toList()) {
      if (!route.isActive) continue;
      route.isCurrent ? navigator.pop() : navigator.removeRoute(route);
    }
    return true;
  }
}

/// Shows [content] as one page of the modal: a bottom sheet on the mobile
/// shell, a dialog of [KLayout.dialog] on the desktop shell, over every
/// navigator. The first page is the modal, later ones stack over it (the
/// parent recedes behind it); Esc and Back close the topmost.
Future<void> showTranslateFrame(
  BuildContext context,
  TranslateModalControl control,
  WidgetBuilder content, {
  bool stacked = false,
}) {
  Widget framed(BuildContext context) =>
      _FrameScope(control: control, child: content(context));
  return showKSheet<void>(
    context,
    maxWidth: KLayout.dialog,
    // Only the sheet has an 85% cap. The desktop card fits its content.
    desktopMaxHeight: double.infinity,
    useRootNavigator: true,
    stacked: stacked,
    builder: framed,
  );
}

/// Registers the enclosing [ModalRoute] with [control] while mounted so
/// [TranslateModalControl.closeAll] closes auxiliary routes (such as the
/// Model / Style picker) together with the modal pages.
class TranslateRouteTracker extends StatefulWidget {
  const TranslateRouteTracker({
    super.key,
    required this.control,
    required this.child,
  });

  final TranslateModalControl control;
  final Widget child;

  @override
  State<TranslateRouteTracker> createState() => _TranslateRouteTrackerState();
}

class _TranslateRouteTrackerState extends State<TranslateRouteTracker> {
  ModalRoute<Object?>? _route;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route != null && route != _route) {
      final prev = _route;
      if (prev != null) widget.control._unregister(prev);
      _route = route;
      widget.control._register(route);
    }
  }

  @override
  void dispose() {
    final route = _route;
    if (route != null) widget.control._unregister(route);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Names the page for screen readers and tells the control about its route.
class _FrameScope extends StatelessWidget {
  const _FrameScope({required this.control, required this.child});

  final TranslateModalControl control;
  final Widget child;

  @override
  Widget build(BuildContext context) => TranslateRouteTracker(
    control: control,
    child: Semantics(scopesRoute: true, explicitChildNodes: true, child: child),
  );
}
