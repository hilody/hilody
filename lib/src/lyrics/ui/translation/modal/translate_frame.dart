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

  /// Inside the modal's first page, under its toast host: where a toast that
  /// arrives while the modal is open is shown, so the sheet does not cover it.
  BuildContext? toastContext;

  final List<ModalRoute<Object?>> _routes = [];
  bool _closing = false;
  bool _closeParent = false;

  /// True when the modal is closing or already closed.
  bool get isClosing => _closing;

  /// True when the modal ended due to navigation or a playing-track change and
  /// an enclosing menu underneath should also close.
  bool get closeParent => _closeParent;

  /// Registers [route] synchronously at push time so [closeAll] can close it
  /// even before its first build. If [closeAll] already ran, closes [route]
  /// immediately instead of leaving an orphan.
  void registerRoute(ModalRoute<Object?> route) {
    if (_closing) {
      _closeRoute(route);
      return;
    }
    if (!_routes.contains(route)) {
      _routes.add(route);
      route.popped.whenComplete(() => _routes.remove(route));
    }
  }

  void _closeRoute(ModalRoute<Object?> route) {
    if (!navigator.mounted || !route.isActive) return;
    route.isCurrent ? navigator.pop() : navigator.removeRoute(route);
  }

  /// Closes the sub-pages and the modal, the topmost first. False when it is
  /// already closing, so a caller never acts twice.
  bool closeAll({bool closeParent = false}) {
    if (_closing || !navigator.mounted) return false;
    _closing = true;
    if (closeParent) _closeParent = true;
    for (final route in _routes.reversed.toList()) {
      _closeRoute(route);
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
  if (control.isClosing) return Future<void>.value();
  Widget framed(BuildContext context) => Semantics(
    scopesRoute: true,
    explicitChildNodes: true,
    child: KSheetToastHost(
      overBottom: true,
      child: Builder(
        builder: (inner) {
          if (control.toastContext?.mounted != true) {
            control.toastContext = inner;
          }
          return content(inner);
        },
      ),
    ),
  );
  return showKSheet<void>(
    context,
    maxWidth: KLayout.dialog,
    // Only the sheet has an 85% cap. The desktop card fits its content.
    desktopMaxHeight: double.infinity,
    useRootNavigator: true,
    stacked: stacked,
    onRoutePushed: control.registerRoute,
    builder: framed,
  );
}
