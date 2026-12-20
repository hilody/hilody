import 'package:material_ui/material_ui.dart';

import '../../layout/form_factor.dart';
import '../../tokens/k_layout.dart';
import '../../tokens/k_modal.dart';
import '../../tokens/k_motion.dart';
import '../../tokens/k_space.dart';
import '../k_dialog_stack.dart';
import '../k_modal_esc_scope.dart';
import '../k_modal_surface.dart';
import '../k_row_edges.dart';
import '../k_sheet_stack.dart';

/// Keep a single route (including the sheet's drag controller) while moving
/// the keyed menu between sheet and dialog at the desktop breakpoint.
// Fourth modal route next to kShowBottomSheet; merging them is a follow-up (5c-1 F6 / M3).
class KMenuRoute extends KStackedSheetRoute<void>
    with KDesktopDialogStackMixin<void> {
  KMenuRoute(
    BuildContext context,
    this.menu, {
    bool stacked = false,
    this.onRouteDisposed,
  }) : _scheme = Theme.of(context).colorScheme,
       _isDesktopSurface = FormFactor.of(context) == FormFactor.desktop,
       super(
         scheme: Theme.of(context).colorScheme,
         stacked: stacked,
         builder: (context) => KModalEscScope(
           child: kBuildBottomSheetContent(
             context,
             builder: (_) => menu,
             maxHeightFraction: 0.85,
             fixedHeight: false,
             draggable: true,
             // Keep the last row above the gesture area even on phones reporting no inset.
             bottomGap: KSpace.x6,
             keyboardAware: false,
           ),
         ),
         capturedThemes: InheritedTheme.capture(
           from: context,
           to: Navigator.of(context, rootNavigator: true).context,
         ),
         barrierLabel: MaterialLocalizations.of(context)
             .modalBarrierDismissLabel,
         barrierOnTapHint: MaterialLocalizations.of(
           context,
         ).scrimOnTapHint(MaterialLocalizations.of(context).bottomSheetLabel),
         backgroundColor: KModal.sheetSurface(Theme.of(context).colorScheme),
         shape: KModal.sheetShape,
         clipBehavior: Clip.antiAlias,
         constraints: const BoxConstraints(maxWidth: KLayout.sheet),
         modalBarrierColor: KModalScrim.of(
           Theme.of(context).colorScheme,
           KModalScrim.light,
         ),
         useSafeArea: true,
         isScrollControlled: true,
         sheetAnimationStyle:
             KMotion.routeAnimationStyle(context) ??
             (FormFactor.of(context) == FormFactor.desktop
                 ? const AnimationStyle(
                     duration: KMotion.dialogIn,
                     reverseDuration: KMotion.dialogIn,
                   )
                 : null),
       );

  final Widget menu;

  /// Called when the route itself is disposed (for cleanup if [menu] never
  /// mounted before the route was removed).
  final VoidCallback? onRouteDisposed;
  final ColorScheme _scheme;
  FormFactor? _formFactor;
  bool _isDesktopSurface;
  bool _restoreScheduled = false;

  @override
  bool get isDesktopDialogSurface => _isDesktopSurface;

  @override
  void didChangePrevious(Route<dynamic>? previousRoute) {
    super.didChangePrevious(previousRoute);
    handleDialogDidChangePrevious(previousRoute);
  }

  @override
  void didChangeNext(Route<dynamic>? nextRoute) {
    super.didChangeNext(nextRoute);
    handleDialogDidChangeNext(nextRoute);
  }

  @override
  void didPopNext(Route<dynamic> nextRoute) {
    super.didPopNext(nextRoute);
    handleDialogDidPopNext(nextRoute);
  }

  @override
  void dispose() {
    handleDialogDispose();
    super.dispose();
    onRouteDisposed?.call();
  }

  void _restoreInterruptedDrag() {
    if (_restoreScheduled) return;
    _restoreScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _restoreScheduled = false;
      final c = controller;
      if (c == null ||
          !isActive ||
          c.isAnimating ||
          c.status == AnimationStatus.reverse ||
          c.value >= c.upperBound) {
        return;
      }
      c.forward();
    });
  }

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    return Builder(
      builder: (context) {
        final formFactor = FormFactor.of(context);
        final previous = _formFactor;
        _formFactor = formFactor;
        final isDesktop = formFactor == FormFactor.desktop;
        if (_isDesktopSurface != isDesktop) {
          _isDesktopSurface = isDesktop;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            notifyDesktopDialogSurfaceChanged();
          });
        }
        if (previous != null && previous != formFactor) {
          _restoreInterruptedDrag();
        }
        if (formFactor == FormFactor.mobile) {
          return super.buildPage(context, animation, secondaryAnimation);
        }
        // As showGeneralDialog does: screen readers announce a new route.
        final dialog = Semantics(
          scopesRoute: true,
          explicitChildNodes: true,
          child: KDesktopDialogRecedeHost(
            route: this,
            child: SafeArea(
              child: capturedThemes!.wrap(
                KModalEscScope(
                  child: KRowEdgesScope(edges: KRowEdges.inset, child: menu),
                ),
              ),
            ),
          ),
        );
        return MediaQuery.disableAnimationsOf(context)
            ? dialog
            : kDialogTransition(animation, dialog);
      },
    );
  }

  @override
  Widget buildModalBarrier() => Builder(
    builder: (context) {
      if (FormFactor.of(context) == FormFactor.mobile) {
        return super.buildModalBarrier();
      }
      return ListenableBuilder(
        listenable: dialogVisualChange,
        builder: (context, _) {
          final alpha = hasDesktopDialogBelow
              ? KModalScrim.none
              : KModalScrim.dim;
          final color = KModalScrim.of(_scheme, alpha);
          if (alpha == 0) {
            return ModalBarrier(
              color: color,
              semanticsLabel: barrierLabel,
              onDismiss: () {
                if (isCurrent) navigator!.pop();
              },
            );
          }
          return AnimatedModalBarrier(
            color: animation!.drive(
              ColorTween(
                begin: color.withValues(alpha: 0),
                end: color,
              ).chain(CurveTween(curve: barrierCurve)),
            ),
            semanticsLabel: barrierLabel,
            // Desktop outside clicks dismiss the whole menu, even with a submenu up.
            onDismiss: () {
              if (isCurrent) navigator!.pop();
            },
          );
        },
      );
    },
  );
}

/// Mobile sub-page of a layered ⋮ menu: its own stacked bottom sheet over
/// [KMenuRoute] (or an earlier [KMenuSubSheetRoute]) with its own grip, scroll,
/// drag dismissal, transparent dismissible barrier, and Mochy-style parent
/// receding via [KStackedSheetRoute].
class KMenuSubSheetRoute extends KStackedSheetRoute<void> {
  KMenuSubSheetRoute(
    BuildContext context, {
    required WidgetBuilder builder,
    this.onPopped,
    bool instantEntry = false,
  }) : super(
         scheme: Theme.of(context).colorScheme,
         stacked: true,
         builder: (context) => KModalEscScope(
           child: kBuildBottomSheetContent(
             context,
             builder: builder,
             // Stacked cap (window - topInset - 6 - 24) governs sub-sheets.
             maxHeightFraction: 1,
             fixedHeight: false,
             draggable: true,
             bottomGap: KSpace.x6,
             keyboardAware: false,
           ),
         ),
         capturedThemes: InheritedTheme.capture(
           from: context,
           to: Navigator.of(context, rootNavigator: true).context,
         ),
         barrierLabel: MaterialLocalizations.of(context)
             .modalBarrierDismissLabel,
         barrierOnTapHint: MaterialLocalizations.of(
           context,
         ).scrimOnTapHint(MaterialLocalizations.of(context).bottomSheetLabel),
         backgroundColor: KModal.sheetSurface(Theme.of(context).colorScheme),
         shape: KModal.sheetShape,
         clipBehavior: Clip.antiAlias,
         constraints: const BoxConstraints(maxWidth: KLayout.sheet),
         useSafeArea: true,
         isScrollControlled: true,
         sheetAnimationStyle: instantEntry
             ? AnimationStyle(
                 duration: Duration.zero,
                 reverseDuration: MediaQuery.disableAnimationsOf(context)
                     ? Duration.zero
                     : null,
               )
             : KMotion.routeAnimationStyle(context),
       );

  /// Called once when this route leaves the navigator (pop, external removal,
  /// or replacement), unless [suppressed] was set by the menu coordinator for
  /// a programmatic close, prune or form-factor switch.
  final VoidCallback? onPopped;

  /// Suppresses [onPopped] during coordinator-driven pops/removals.
  bool suppressed = false;

  bool _notified = false;

  void _notifyRemoved() {
    if (_notified || suppressed) return;
    _notified = true;
    onPopped?.call();
  }

  @override
  bool didPop(void result) {
    final popped = super.didPop(result);
    if (popped) _notifyRemoved();
    return popped;
  }

  @override
  void didComplete(void result) {
    super.didComplete(result);
    _notifyRemoved();
  }
}
