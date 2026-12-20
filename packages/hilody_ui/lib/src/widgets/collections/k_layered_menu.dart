import 'dart:async' show Completer, unawaited;

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/rendering.dart' show RenderAbstractViewport;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../tokens/k_layout.dart';
import '../../tokens/k_motion.dart';
import '../k_modal_close_once.dart';
import '../k_modal_surface.dart';
import '../k_row_edges.dart';
import 'k_layered_menu_header.dart';
import 'k_menu_layers.dart';
import 'k_menu_panel.dart';
import 'k_menu_route.dart';
import 'k_menu_row.dart';

export 'k_menu_action_bar.dart';

export 'k_menu_row.dart'
    show KMenuButton, KMenuChip, KMenuPage, KMenuRow, KMenuTrailing;

/// Mobile pages slide over their parents in the same bottom sheet.
/// Desktop pages sit beside a centred dialog. Back and Esc retreat one
/// level. A chosen action closes the menu before running.
/// [viaKeyboard] (opened with Menu, Shift+F10) focuses the first row at once.
/// Otherwise no row shows a focus ring until an arrow key is pressed: Linux
/// always reports the traditional highlight mode, so autofocus would draw a
/// ring on a menu opened with the mouse.
Future<void> showKLayeredMenu(
  BuildContext context, {
  required KMenuPage root,
  String? backTooltip,
  bool viaKeyboard = false,
  FocusNode? returnFocus,
}) {
  final route = KMenuRoute(
    context,
    _MenuBody(
      key: GlobalKey(),
      root: root,
      backTooltip: backTooltip,
      viaKeyboard: viaKeyboard,
    ),
  );
  return kReturnFocusAfter<void>(
    Navigator.of(context, rootNavigator: true).push(route),
    returnFocus,
  );
}

/// Sizes of the desktop dialog.
abstract final class KLayeredMenu {
  static const double desktopWidth = KLayout.dialog;
  static const double desktopMaxHeight = 640;
}

class _MenuBody extends StatefulWidget {
  const _MenuBody({
    required this.root,
    super.key,
    this.backTooltip,
    this.viaKeyboard = false,
  });

  final KMenuPage root;
  final String? backTooltip;
  final bool viaKeyboard;

  @override
  State<_MenuBody> createState() => _MenuBodyState();
}

class _MenuBodyState extends State<_MenuBody> with KModalCloseOnce<_MenuBody> {
  late final List<MenuLevel> _stack = [MenuLevel(widget.root)];
  late bool _keyboard = widget.viaKeyboard;
  final _wrapper = FocusNode(debugLabel: 'KLayeredMenu', skipTraversal: true);
  int _navGeneration = 0;
  bool _pruneScheduled = false;

  void _push(MenuLevel source, KMenuRow row) {
    if (closing || row.opens == null || !identical(_stack.last, source)) return;
    setState(() => _stack.add(MenuLevel(row.opens!, openerId: menuRowId(row))));
    _focusAfterNavigation();
  }

  void _back() {
    if (_stack.length == 1 || closing) return;
    final openerId = _stack.last.openerId;
    setState(() => _stack.removeLast());
    _focusAfterNavigation(_stack.last, openerId);
  }

  int? _firstMissingOpenerLevel() {
    for (var i = 1; i < _stack.length; i++) {
      final opener = _stack[i - 1].rowById(_stack[i].openerId);
      if (opener == null || opener.opens == null) return i;
    }
    return null;
  }

  void _schedulePruneIfNeeded() {
    if (_pruneScheduled || _firstMissingOpenerLevel() == null) return;
    _pruneScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _pruneScheduled = false;
      if (!mounted || closing) return;
      final missing = _firstMissingOpenerLevel();
      if (missing == null) return;
      setState(() => _stack.removeRange(missing, _stack.length));
      _focusMenu();
    });
  }

  void _focusMenu() {
    final gen = ++_navGeneration;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || closing || gen != _navGeneration) return;
      _wrapper.requestFocus();
    });
  }

  Iterable<MenuRowFocusNode> get _rows => _wrapper.descendants
      .whereType<MenuRowFocusNode>()
      .where((node) => node.canRequestFocus);

  void _focusAfterNavigation([MenuLevel? level, Object? openerId]) {
    final gen = ++_navGeneration;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || closing || gen != _navGeneration) return;
      if (!_keyboard) {
        _wrapper.requestFocus();
        return;
      }
      if (level == null) {
        final row = _rows.firstOrNull;
        if (row != null &&
            row.context?.mounted == true &&
            row.canRequestFocus) {
          row.requestFocus();
          return;
        }
        _wrapper.requestFocus();
        return;
      }
      if (!identical(level, _stack.last) || level.rowById(openerId) == null) {
        _wrapper.requestFocus();
        return;
      }
      _revealAndFocus(level, openerId!, gen);
    });
  }

  void _revealAndFocus(MenuLevel level, Object openerId, int gen) {
    final node = level.rowNode(openerId);
    final rowContext = node?.context;
    if (node != null &&
        rowContext != null &&
        rowContext.mounted &&
        node.canRequestFocus &&
        _isRowVisible(rowContext)) {
      node.requestFocus();
      return;
    }
    _wrapper.requestFocus();
    unawaited(_scrollAndFocusRow(level, openerId, gen));
  }

  Future<void> _scrollAndFocusRow(
    MenuLevel level,
    Object openerId,
    int gen,
  ) async {
    bool active() =>
        mounted &&
        !closing &&
        gen == _navGeneration &&
        _keyboard &&
        identical(level, _stack.last);

    final reduce = MediaQuery.disableAnimationsOf(context);
    final duration = reduce ? Duration.zero : KMotion.fast;

    for (var attempt = 0; attempt < 4; attempt++) {
      if (!active()) return;
      final existing = level.rowNode(openerId);
      if (existing?.context?.mounted == true) break;
      final panel = level.panelKey.currentState;
      if (panel == null) return;
      final moved = await panel.scrollTowardRow(
        openerId,
        duration: duration,
        curve: KMotion.dialogCurve,
      );
      if (!moved || !active()) return;
      await _nextFrame();
    }

    if (!active()) return;
    final node = level.rowNode(openerId);
    final rowContext = node?.context;
    if (node == null || rowContext == null || !rowContext.mounted) {
      _wrapper.requestFocus();
      return;
    }
    await Scrollable.ensureVisible(
      rowContext,
      alignment: 0.5,
      duration: duration,
      curve: KMotion.dialogCurve,
    );
    if (!active()) return;
    final target = level.rowNode(openerId);
    if (target != null &&
        target.context?.mounted == true &&
        target.canRequestFocus) {
      target.requestFocus();
    } else {
      _wrapper.requestFocus();
    }
  }

  bool _isRowVisible(BuildContext rowContext) {
    final box = rowContext.findRenderObject() as RenderBox?;
    if (box == null || !box.attached || !box.hasSize) return false;
    final viewport = RenderAbstractViewport.maybeOf(box) as RenderBox?;
    if (viewport == null || !viewport.attached || !viewport.hasSize) {
      return true;
    }
    final rect = box.localToGlobal(Offset.zero, ancestor: viewport) & box.size;
    return rect.top >= -0.5 && rect.bottom <= viewport.size.height + 0.5;
  }

  Future<void> _nextFrame() {
    final completer = Completer<void>();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!completer.isCompleted) completer.complete();
    });
    WidgetsBinding.instance.scheduleFrame();
    return completer.future;
  }

  @override
  void dispose() {
    _wrapper.dispose();
    super.dispose();
  }

  /// Any navigation key makes the menu a keyboard one. An arrow with nothing
  /// focused inside (the wrapper holds focus) focuses the first row (Down) or
  /// the last built one (Up); with a row focused the default traversal moves
  /// from that row.
  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.escape) _keyboard = true;
    if (key == LogicalKeyboardKey.arrowLeft && _stack.length > 1) {
      _keyboard = true;
      _back();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowRight) {
      final focused = FocusManager.instance.primaryFocus;
      if (focused is! MenuRowFocusNode) return KeyEventResult.ignored;
      final source = focused.context;
      final tile = source?.findAncestorWidgetOfExactType<KMenuRowTile>();
      if (tile != null && tile.row.active && tile.row.opens != null) {
        _keyboard = true;
        tile.onOpen?.call();
        return KeyEventResult.handled;
      }
    }
    final down = key == LogicalKeyboardKey.arrowDown;
    final up = key == LogicalKeyboardKey.arrowUp;
    if (down || up || key == LogicalKeyboardKey.tab) {
      _keyboard = true;
      _navGeneration++;
    }
    if (!(down || up) || !node.hasPrimaryFocus) return KeyEventResult.ignored;
    final rows = _rows;
    if (rows.isEmpty) return KeyEventResult.ignored;
    (down ? rows.first : rows.last).requestFocus();
    return KeyEventResult.handled;
  }

  Widget _panel(BuildContext _, int index) {
    final level = _stack[index];
    final page = level.page;
    final child = _stack.elementAtOrNull(index + 1);
    final top = _stack.last;
    // A visible desktop parent may replace the branch it was displaying.
    // A second event from the same frame must not replace a newly opened one.
    bool selectLevel() {
      if (!mounted ||
          closing ||
          !identical(top, _stack.last) ||
          ModalRoute.of(context)?.isActive != true) {
        return false;
      }
      if (child != null) {
        setState(() => _stack.removeRange(index + 1, _stack.length));
      }
      return true;
    }

    return KMenuPanel(
      key: level.panelKey,
      page: page,
      backTooltip: widget.backTooltip,
      onBack: index > 0
          ? () {
              if (selectLevel()) _back();
            }
          : null,
      onHeader: page.onHeaderTap == null
          ? null
          : () {
              if (selectLevel()) page.onHeaderTap!(_keyboard);
            },
      onActivate: (effect) {
        if (selectLevel() && requestModalClose()) effect();
      },
      onStay: (effect) {
        if (selectLevel()) effect();
      },
      onOpen: (row) {
        if (selectLevel()) _push(level, row);
      },
      openRowId: child?.openerId,
      onAttachRowNode: level.attachRow,
      onDetachRowNode: level.detachRow,
      onOpenRowMissing: _schedulePruneIfNeeded,
      autofocus: index == 0 && widget.viaKeyboard,
    );
  }

  @override
  Widget build(BuildContext context) {
    _schedulePruneIfNeeded();
    final sub = _stack.length > 1;
    return PopScope(
      canPop: !sub,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && sub) _back();
      },
      child: CallbackShortcuts(
        bindings: kMenuHeaderBindings(page: _stack.last.page, sub: sub),
        child: Focus(
          focusNode: _wrapper,
          autofocus: !_keyboard,
          onKeyEvent: _onKey,
          child: Listener(
            onPointerDown: (event) {
              if (event.kind == PointerDeviceKind.mouse) _keyboard = false;
            },
            child: FocusTraversalGroup(
              child: KMenuLayers(
                desktop: !kHostIsSheet(context),
                levels: _stack,
                panel: _panel,
                back: _back,
                width: KLayeredMenu.desktopWidth,
                maxHeight: KLayeredMenu.desktopMaxHeight,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
