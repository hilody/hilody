import 'package:material_ui/material_ui.dart';

import '../../layout/form_factor.dart';
import '../../tokens/k_layout.dart';
import '../../tokens/k_modal.dart';
import '../../tokens/k_motion.dart';
import '../../tokens/k_space.dart';
import '../k_modal_esc_scope.dart';
import '../k_modal_surface.dart';
import '../k_row_edges.dart';

/// Keep a single route (including the sheet's drag controller) while moving
/// the keyed menu between sheet and dialog at the desktop breakpoint.
// Fourth modal route next to kShowBottomSheet; merging them is a follow-up (5c-1 F6 / M3).
class KMenuRoute extends ModalBottomSheetRoute<void> {
  KMenuRoute(BuildContext context, this.menu)
    : _scheme = Theme.of(context).colorScheme,
      super(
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
            edgeToEdge: true,
          ),
        ),
        capturedThemes: InheritedTheme.capture(
          from: context,
          to: Navigator.of(context, rootNavigator: true).context,
        ),
        barrierLabel: MaterialLocalizations.of(context)
            .modalBarrierDismissLabel,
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
  final ColorScheme _scheme;
  FormFactor? _formFactor;
  bool _restoreScheduled = false;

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
          child: SafeArea(
            child: capturedThemes!.wrap(
              KModalEscScope(
                child: KRowEdgesScope(edges: KRowEdges.inset, child: menu),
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
      final color = KModalScrim.of(_scheme, KModalScrim.dim);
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
}
