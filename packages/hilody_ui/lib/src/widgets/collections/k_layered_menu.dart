import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../layout/form_factor.dart';
import '../../tokens/k_layout.dart';
import '../../tokens/k_space.dart';
import '../k_modal_close_once.dart';
import '../k_modal_surface.dart';
import '../k_row_edges.dart';
import 'k_layered_menu_header.dart';
import 'k_menu_layers.dart';
import 'k_menu_panel.dart';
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
  final desktop = FormFactor.of(context) == FormFactor.desktop;
  Widget body(BuildContext _) => _MenuBody(
    desktop: desktop,
    root: root,
    backTooltip: backTooltip,
    viaKeyboard: viaKeyboard,
  );
  if (!desktop) {
    return kShowBottomSheet<void>(
      context,
      builder: body,
      maxHeightFraction: 0.85,
      // Some phones report no bottom inset at all (MIUI full-screen
      // gestures): the gap keeps the last row off the gesture area.
      bottomGap: KSpace.x6,
      keyboardAware: false,
      returnFocus: returnFocus,
    );
  }
  return kShowDialogRoute<void>(
    context,
    builder: (context) =>
        KRowEdgesScope(edges: KRowEdges.inset, child: body(context)),
    returnFocus: returnFocus,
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
    required this.desktop,
    this.backTooltip,
    this.viaKeyboard = false,
  });

  final bool desktop;
  final KMenuPage root;
  final String? backTooltip;
  final bool viaKeyboard;

  @override
  State<_MenuBody> createState() => _MenuBodyState();
}

class _MenuBodyState extends State<_MenuBody> with KModalCloseOnce<_MenuBody> {
  late final List<MenuLevel> _stack = [
    (page: widget.root, opener: null, anchor: Rect.zero),
  ];
  late bool _keyboard = widget.viaKeyboard;
  final _wrapper = FocusNode(debugLabel: 'KLayeredMenu');

  void _push(KMenuRow row, BuildContext source) {
    if (closing || row.opens == null) return;
    var anchor = Rect.zero;
    if (widget.desktop) {
      final route = context.findRenderObject()! as RenderBox;
      final tile = source.findRenderObject()! as RenderBox;
      final offset =
          tile.localToGlobal(Offset.zero, ancestor: route) -
          route.size.center(Offset.zero);
      final width = _stack.length == 1
          ? KLayeredMenu.desktopWidth
          : KMenuLayers.submenuWidth;
      anchor = Rect.fromCenter(
        center: Offset(offset.dx + tile.size.width / 2, offset.dy),
        width: width,
        height: 0,
      );
    }
    setState(() => _stack.add((page: row.opens!, opener: row, anchor: anchor)));
    _focusAfterNavigation(null);
  }

  void _back() {
    if (_stack.length == 1 || closing) return;
    final opener = _stack.last.opener;
    setState(() => _stack.removeLast());
    _focusAfterNavigation(opener);
  }

  void _focusAfterNavigation(KMenuRow? target) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_keyboard || (widget.desktop && target != null)) {
        for (final d in _wrapper.descendants) {
          if (!d.canRequestFocus) continue;
          final tile = d.context?.findAncestorWidgetOfExactType<KMenuRowTile>();
          if (tile == null ||
              (target != null && !identical(tile.row, target))) {
            continue;
          }
          d.requestFocus();
          return;
        }
      }
      _wrapper.requestFocus();
    });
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
    if (key == LogicalKeyboardKey.arrowLeft && _stack.length > 1) {
      _keyboard = true;
      _back();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowRight) {
      final source = FocusManager.instance.primaryFocus?.context;
      final tile = source?.findAncestorWidgetOfExactType<KMenuRowTile>();
      if (tile != null && tile.row.active && tile.row.opens != null) {
        _keyboard = true;
        _push(tile.row, source!);
        return KeyEventResult.handled;
      }
    }
    final down = key == LogicalKeyboardKey.arrowDown;
    final up = key == LogicalKeyboardKey.arrowUp;
    if (down || up || key == LogicalKeyboardKey.tab) _keyboard = true;
    if (!(down || up) || !node.hasPrimaryFocus) return KeyEventResult.ignored;
    final rows = [
      for (final d in node.descendants)
        if (d.canRequestFocus &&
            d.context?.findAncestorWidgetOfExactType<KMenuRowTile>() != null)
          d,
    ];
    if (rows.isEmpty) return KeyEventResult.ignored;
    (down ? rows.first : rows.last).requestFocus();
    return KeyEventResult.handled;
  }

  void _activate(VoidCallback effect) {
    if (requestModalClose()) effect();
  }

  Widget _panel(BuildContext context, int index) {
    final page = _stack[index].page;
    return KMenuPanel(
      page: page,
      backTooltip: widget.backTooltip,
      onBack: index > 0 ? _back : null,
      onHeader: page.onHeaderTap == null
          ? null
          : () => page.onHeaderTap!(_keyboard),
      onActivate: _activate,
      onOpen: _push,
      openRow: _stack.elementAtOrNull(index + 1)?.opener,
      autofocus: index == 0 && widget.viaKeyboard,
    );
  }

  @override
  Widget build(BuildContext context) {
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
          child: FocusTraversalGroup(
            child: KMenuLayers(
              desktop: widget.desktop,
              levels: _stack,
              panel: _panel,
              back: _back,
              width: KLayeredMenu.desktopWidth,
              maxHeight: KLayeredMenu.desktopMaxHeight,
            ),
          ),
        ),
      ),
    );
  }
}
