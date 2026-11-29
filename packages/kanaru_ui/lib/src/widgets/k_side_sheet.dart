import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../layout/form_factor.dart';
import '../tokens/k_motion.dart';
import '../tokens/k_shape.dart';
import 'k_icon_button.dart';
import 'k_modal_esc_scope.dart';
import 'k_row_edges.dart';
import 'k_sheet.dart';
import 'selection_row_trailing.dart';

/// Scrim behind a side sheet.
const double _sideSheetScrim = 0.32;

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
  bool useRootNavigator = true,
  FocusNode? returnFocus,
}) {
  final reduce = MediaQuery.disableAnimationsOf(context);
  final scheme = Theme.of(context).colorScheme;
  final slide = CurveTween(curve: KMotion.emphasized);
  final result = showGeneralDialog<T>(
    context: context,
    useRootNavigator: useRootNavigator,
    barrierDismissible: true,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: scheme.scrim.withValues(alpha: _sideSheetScrim),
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
    pageBuilder: (context, _, _) => KModalEscScope(
      child: Align(
        alignment: AlignmentDirectional.centerEnd,
        child: SizedBox(
          width: width ?? _shellWidth(context),
          height: double.infinity,
          child: Material(
            color: Theme.of(context).colorScheme.surfaceContainerLow,
            elevation: 6,
            shadowColor: Theme.of(context).colorScheme.shadow,
            shape: KShape.of(
              BorderRadiusDirectional.horizontal(start: KRadius.md.topLeft)
                  .resolve(Directionality.of(context)),
              continuous: true,
            ),
            clipBehavior: Clip.antiAlias,
            child: SafeArea(
              child: KRowEdgesScope(
                edges: KRowEdges.inset,
                child: rowArrows
                    ? _RowArrows(child: builder(context))
                    : builder(context),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  if (returnFocus == null) return result;
  return result.whenComplete(() {
    // After the route's own focus handling has run.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (returnFocus.context?.mounted == true) returnFocus.requestFocus();
    });
  });
}

/// Width of the side sheet [showKAdaptiveSheet] opens on the desktop shell.
const double _adaptiveSideWidth = 400;

/// Max height of the bottom sheet [showKAdaptiveSheet] opens on the mobile
/// shell.
const double _adaptiveSheetHeight = 0.82;

/// Options sheet that fits the shell: a bottom sheet with a grip (82 % high at
/// most, swipe down closes) on the mobile shell, a 400 wide side sheet on the
/// desktop shell. Both are modal, sit above the whole window and return focus
/// to [returnFocus]. The shell is chosen here, never by the caller.
Future<T?> showKAdaptiveSheet<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  FocusNode? returnFocus,
}) {
  if (FormFactor.of(context) == FormFactor.desktop) {
    return showKSideSheet<T>(
      context,
      builder: builder,
      width: _adaptiveSideWidth,
      returnFocus: returnFocus,
    );
  }
  return showKSheetScrimmed<T>(
    context,
    builder: builder,
    maxHeightFraction: _adaptiveSheetHeight,
    useRootNavigator: true,
    alwaysBottom: true,
    scrimAlpha: _sideSheetScrim,
    returnFocus: returnFocus,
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
  const _RowArrows({required this.child});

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
    if (_isHeaderButton(primary) && down) {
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
    canRequestFocus: false,
    skipTraversal: true,
    onKeyEvent: _onKey,
    child: child,
  );
}
