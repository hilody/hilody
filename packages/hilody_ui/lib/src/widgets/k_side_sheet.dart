import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../layout/form_factor.dart';
import '../tokens/k_modal.dart';
import '../tokens/k_motion.dart';
import 'k_busy_modal_scope.dart';
import 'k_icon_button.dart';
import 'k_modal_esc_scope.dart';
import 'k_modal_surface.dart';
import 'k_row_edges.dart';
import 'selection_row_trailing.dart';

/// Side sheet width on the desktop shell.
const double _desktopSideWidth = 380;

/// Side sheet width cap on the mobile shell, and the share of the window it
/// may take there.
const double _mobileSideMaxWidth = 360;
const double _mobileSideWindowShare = 0.88;

/// Modal sheet docked to the trailing edge of the window, [width] wide
/// (clamped to the window), full height, left corners rounded. A null [width]
/// follows the shell: 380 on desktop, `min(360, 88 % of the window)` on mobile.
///
/// With [rowArrows], Up / Down move focus between the sheet's `SelectionRow`s
/// (from a button of the sheet header, Down goes to the selected row, else the
/// first). Text fields and other controls keep their arrow keys: Down from a
/// text field does nothing here. Off by default.
///
/// Shown above every nested navigator by default ([useRootNavigator]), so it
/// also covers the sidebar, top bar and player bar. Slides in over
/// [KMotion.normal]; with reduced motion it just appears. A tap on the scrim
/// and Esc / Back close it, Tab stays inside it, and [returnFocus] gets focus
/// after it closes (only while still attached to the tree).
Future<T?> showKSideSheet<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  double? width,
  bool rowArrows = false,
  bool focusSheet = false,
  bool useRootNavigator = true,
  FocusNode? returnFocus,
  ValueListenable<bool>? busy,
}) {
  final reduce = MediaQuery.disableAnimationsOf(context);
  final scheme = Theme.of(context).colorScheme;
  final slide = CurveTween(curve: KMotion.emphasized);
  // reuse-ok: kui-raw-dialog: modal surface owner: side sheet route
  final result = showGeneralDialog<T>(
    context: context,
    useRootNavigator: useRootNavigator,
    barrierDismissible: true,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: KModalScrim.of(scheme, KModalScrim.light),
    transitionDuration: reduce ? Duration.zero : KMotion.normal,
    transitionBuilder: (context, animation, _, child) {
      if (reduce) return child;
      final rtl = Directionality.of(context) == TextDirection.rtl;
      return SlideTransition(
        position: animation.drive(
          Tween(begin: Offset(rtl ? -1 : 1, 0), end: Offset.zero).chain(slide),
        ),
        child: child,
      );
    },
    pageBuilder: (context, _, _) {
      final scoped = KModalEscScope(
        child: Align(
          alignment: AlignmentDirectional.centerEnd,
          child: SizedBox(
            width: width ?? _shellWidth(context),
            height: double.infinity,
            child: Material(
              color: KModal.sideSurface(Theme.of(context).colorScheme),
              elevation: 6,
              shadowColor: Theme.of(context).colorScheme.shadow,
              shape: KModal.sideShape(Directionality.of(context)),
              clipBehavior: Clip.antiAlias,
              child: SafeArea(
                child: KRowEdgesScope(
                  edges: KRowEdges.inset,
                  child: rowArrows
                      ? _RowArrows(
                          focusSheet: focusSheet,
                          child: Builder(builder: builder),
                        )
                      : Builder(builder: builder),
                ),
              ),
            ),
          ),
        ),
      );
      if (busy == null) return scoped;
      return KBusyModalScope(busy: busy, child: scoped);
    },
  );
  return kReturnFocusAfter<T>(result, returnFocus);
}

/// Width of the side sheet [showKAdaptiveSheet] opens on the desktop shell.
const double _adaptiveSideWidth = 400;

/// Options sheet that fits the shell: a bottom sheet with a grip (swipe
/// down closes) on the mobile shell, a 400 wide side sheet on the
/// desktop shell. Both are modal, sit above the whole window and return focus
/// to [returnFocus]. The shell is chosen here, never by the caller.
Future<T?> showKAdaptiveSheet<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  FocusNode? returnFocus,
  ValueListenable<bool>? busy,
}) {
  if (FormFactor.of(context) == FormFactor.desktop) {
    return showKSideSheet<T>(
      context,
      builder: builder,
      width: _adaptiveSideWidth,
      returnFocus: returnFocus,
      busy: busy,
    );
  }
  return kShowBottomSheet<T>(
    context,
    builder: builder,
    useRootNavigator: true,
    returnFocus: returnFocus,
    busy: busy,
  );
}

double _shellWidth(BuildContext context) =>
    FormFactor.of(context) == FormFactor.desktop
    ? _desktopSideWidth
    : math.min(
        _mobileSideMaxWidth,
        _mobileSideWindowShare * MediaQuery.sizeOf(context).width,
      );

/// Up / Down between the rows of a sheet; see [showKSideSheet].
class _RowArrows extends StatelessWidget {
  const _RowArrows({required this.child, required this.focusSheet});

  final bool focusSheet;

  final Widget child;

  static bool _isRow(FocusNode node) {
    final context = node.context;
    return context != null &&
        SelectionRowMarker.maybeOf(context) != null &&
        !SelectionRowActionZone.isIn(context) &&
        !_inTextField(context);
  }

  /// Focus in a text field or in a control attached to one (a clear / search
  /// suffix): its arrow keys are never taken.
  static bool _inTextField(BuildContext context) =>
      // reuse-ok: text-input-focus: wider on purpose
      context.findAncestorWidgetOfExactType<EditableText>() != null ||
      context.findAncestorWidgetOfExactType<InputDecorator>() != null ||
      context.findAncestorWidgetOfExactType<TextField>() != null;

  /// A non-text button of the sheet outside any row (the header's close).
  static bool _isHeaderButton(FocusNode node) {
    final context = node.context;
    return context != null &&
        SelectionRowMarker.maybeOf(context) == null &&
        !_inTextField(context) &&
        context.findAncestorWidgetOfExactType<KIconButton>() != null;
  }

  KeyEventResult _onKey(FocusNode scope, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final down = event.logicalKey == LogicalKeyboardKey.arrowDown;
    final up = event.logicalKey == LogicalKeyboardKey.arrowUp;
    if (!down && !up) return KeyEventResult.ignored;
    final primary = FocusManager.instance.primaryFocus;
    if (primary == null) return KeyEventResult.ignored;
    final rows = [
      for (final node in scope.descendants)
        if (node.canRequestFocus && _isRow(node)) node,
    ];
    if (rows.isEmpty) return KeyEventResult.ignored;
    if (_isRow(primary)) {
      final i = rows.indexOf(primary);
      final target = i + (down ? 1 : -1);
      // No wrap: the first / last row keeps focus.
      if (i >= 0 && target >= 0 && target < rows.length) {
        rows[target].requestFocus();
      }
      return KeyEventResult.handled;
    }
    if (down && (primary == scope || _isHeaderButton(primary))) {
      final selected = rows.where(
        (n) => SelectionRowMarker.maybeOf(n.context!)?.selected == true,
      );
      (selected.isNotEmpty ? selected.first : rows.first).requestFocus();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) => Focus(
    // Start on the sheet so Down works without highlighting a button.
    autofocus: focusSheet,
    canRequestFocus: focusSheet,
    skipTraversal: true,
    onKeyEvent: _onKey,
    child: child,
  );
}
