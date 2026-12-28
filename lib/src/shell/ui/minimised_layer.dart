import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../state/minimised_items.dart';
import 'dock_geometry.dart';
import 'minimised_look.dart';

// The route over the whole app that shows the minimised things, and what its
// states share.

/// Where the box of [context] stands over the whole app, as distances from the
/// end and the bottom that also hold in a route over it. Under a dock that is
/// coming back: the place it comes to rest at.
({double end, double bottom}) minimisedPlaceOf(BuildContext context) {
  final over =
      Navigator.of(context, rootNavigator: true).context.findRenderObject()!
          as RenderBox;
  final box = context.findRenderObject()! as RenderBox;
  final rect = box.localToGlobal(Offset.zero, ancestor: over) & box.size;
  // What is left of the fold. It only runs with the button beside the bar.
  final sunk =
      (KDockFold.maybeOf(context)?.progress.value ?? 0) *
      dockFoldDrop(
        Theme.of(context).platform,
        MediaQuery.paddingOf(context).bottom,
      );
  return (
    end: Directionality.of(context) == TextDirection.ltr
        ? over.size.width - rect.right
        : rect.left,
    bottom: over.size.height - rect.bottom + 0 * sunk,
  );
}

/// The button's rectangle at [place], over the whole app of [context].
Rect minimisedRectOf(
  BuildContext context,
  ({double end, double bottom}) place,
) {
  final over =
      Navigator.of(context, rootNavigator: true).context.findRenderObject()!
          as RenderBox;
  final left = Directionality.of(context) == TextDirection.rtl
      ? over.size.width - place.end - dockButton
      : place.end;
  return Rect.fromLTWH(
    left,
    over.size.height - place.bottom - dockButton,
    dockButton,
    dockButton,
  );
}

/// Pushes the route over everything; its result is run once it has gone, else
/// [returnFocus] gets the focus back. Does nothing while something already
/// lies over the route of [context]. The future ends when the route is gone,
/// its way out included.
Future<void> showMinimisedLayer(
  BuildContext context, {
  required FocusNode returnFocus,
  required Color scrim,
  required Duration duration,
  required RoutePageBuilder pageBuilder,
  required RouteTransitionsBuilder transitionBuilder,
}) {
  if (ModalRoute.of(context)?.isCurrent == false) return Future.value();
  final route = RawDialogRoute<VoidCallback>(
    barrierColor: scrim,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    transitionDuration: duration,
    pageBuilder: (context, animation, secondary) =>
        KModalEscScope(child: pageBuilder(context, animation, secondary)),
    transitionBuilder: transitionBuilder,
  );
  final popped = Navigator.of(context, rootNavigator: true).push(route);
  unawaited(
    popped.then((open) {
      // Opened after the pop, and the focus stays with what was opened: a
      // frame later the button would take it from there.
      if (open != null) {
        open();
        return;
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final from = returnFocus.context;
        // Taken from under another page, the focus stays in that page.
        if (from != null &&
            from.mounted &&
            returnFocus.canRequestFocus &&
            ModalRoute.of(from)?.isCurrent != false) {
          returnFocus.requestFocus();
        }
      });
    }),
  );
  return route.completed;
}

/// The state of a [showMinimisedLayer] route: what it shows, and when it
/// leaves by itself.
mixin MinimisedLayer<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  /// Taken where the route was opened from: it is not below the host.
  MinimisedReach get reach;

  /// Where the button under the route is, as [minimisedPlaceOf] measured it.
  ({double end, double bottom}) get place;

  /// With fewer minimised things than this the route leaves.
  int get least;

  /// What is shown, newest last, in the order it opened with: one that moved
  /// under the finger would have the wrong thing closed.
  var items = const <MinimisedItem>[];

  ModalRoute<Object?>? route;
  (Size, double, double)? _window;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    route = ModalRoute.of(context);
    final insets = MediaQuery.viewPaddingOf(context);
    // A half turn keeps the size and swaps the side insets.
    final window = (MediaQuery.sizeOf(context), insets.left, insets.right);
    final before = _window;
    _window = window;
    // The button these came from moves or goes with the window.
    if (before != null && before != window) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) leave();
      });
    }
  }

  /// Takes this route away, also from under a dialog.
  void leave() {
    final route = this.route;
    if (route == null || !route.isActive) return;
    final navigator = route.navigator!;
    route.isCurrent ? navigator.pop() : navigator.removeRoute(route);
  }

  void open(MinimisedKind kind) {
    final route = this.route;
    if (route == null || !route.isCurrent) return;
    final from = minimisedRectOf(context, place);
    route.navigator!.pop<VoidCallback>(
      () => openMinimised(reach, kind, from: from),
    );
  }

  /// To be called by build. Follows the list for what is said and for which
  /// are gone, never for its order. The last ones are drawn to the end while
  /// the route goes.
  void watchItems() {
    ref.listen(minimisedItemsProvider, (_, next) {
      if (next.where((i) => i.minimised).length < least) leave();
    });
    final now = ref
        .watch(minimisedItemsProvider)
        .where((i) => i.minimised)
        .toList();
    if (now.length < least || route?.isActive == false) {
      // One went before the first build, which the listener above never heard.
      if (items.isEmpty) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) leave();
        });
      }
      return;
    }
    items = [
      for (final old in items) ...now.where((i) => i.kind == old.kind),
      ...now.where((i) => !items.any((old) => old.kind == i.kind)),
    ];
  }
}
