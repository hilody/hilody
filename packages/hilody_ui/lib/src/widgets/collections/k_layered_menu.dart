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

/// Mobile sub-pages open as separate stacked bottom sheets while their parent
/// sheet recedes behind them. Desktop pages sit beside a centred dialog. Back
/// and Esc retreat one level. A chosen action closes the menu before running.
/// [viaKeyboard] (opened with Menu, Shift+F10) focuses the first row at once.
/// Otherwise no row shows a focus ring until an arrow key is pressed: Linux
/// always reports the traditional highlight mode, so autofocus would draw a
/// ring on a menu opened with the mouse.
/// [onDisposed] fires once the menu widget has unmounted from the overlay (or
/// when the route is disposed without ever mounting), so callers can keep live
/// [ValueListenable]s valid through the exit animation while cancelling backing
/// subscriptions as soon as the returned future settles.
Future<void> showKLayeredMenu(
  BuildContext context, {
  required KMenuPage root,
  String? backTooltip,
  bool viaKeyboard = false,
  bool stacked = false,
  FocusNode? returnFocus,
  VoidCallback? onDisposed,
}) {
  var bodyMounted = false;
  var disposedCalled = false;
  void notifyDisposed() {
    if (disposedCalled) return;
    disposedCalled = true;
    onDisposed?.call();
  }

  final route = KMenuRoute(
    context,
    _MenuBody(
      key: GlobalKey(),
      root: root,
      backTooltip: backTooltip,
      viaKeyboard: viaKeyboard,
      onMounted: () => bodyMounted = true,
      onDisposed: notifyDisposed,
    ),
    stacked: stacked,
    onRouteDisposed: () {
      if (!bodyMounted) notifyDisposed();
    },
  );
  try {
    return kReturnFocusAfter<void>(
      Navigator.of(context, rootNavigator: true).push(route),
      returnFocus,
    );
  } catch (_) {
    notifyDisposed();
    rethrow;
  }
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
    this.onMounted,
    this.onDisposed,
  });

  final KMenuPage root;
  final String? backTooltip;
  final bool viaKeyboard;
  final VoidCallback? onMounted;
  final VoidCallback? onDisposed;

  @override
  State<_MenuBody> createState() => _MenuBodyState();
}

class _MenuBodyState extends State<_MenuBody> with KModalCloseOnce<_MenuBody> {
  late final List<MenuLevel> _stack = [MenuLevel(widget.root)];
  final List<KMenuSubSheetRoute> _subRoutes = [];
  final _stackVersion = ValueNotifier<int>(0);
  late bool _keyboard = widget.viaKeyboard;
  final _wrapper = FocusNode(debugLabel: 'KLayeredMenu', skipTraversal: true);
  final Map<MenuLevel, FocusNode> _subWrappers = {};
  NavigatorState? _navigator;
  bool? _lastDesktop;
  bool _formFactorSyncScheduled = false;
  bool _pendingMobileMirror = false;
  bool _overRunning = false;
  int _navGeneration = 0;
  bool _pruneScheduled = false;

  bool get _isDesktop => _lastDesktop ?? !kHostIsSheet(context);

  @override
  void initState() {
    super.initState();
    widget.onMounted?.call();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _navigator = Navigator.of(context, rootNavigator: true);
    final rootRoute = ModalRoute.of(context);
    if (_pendingMobileMirror &&
        rootRoute != null &&
        rootRoute.isActive &&
        rootRoute.isCurrent &&
        !_isDesktop) {
      _pendingMobileMirror = false;
      _scheduleFormFactorSync();
    }
  }

  void _mutateStack(VoidCallback mutate) {
    setState(mutate);
    _stackVersion.value++;
  }

  void _push(MenuLevel source, KMenuRow row) {
    if (closing ||
        _overRunning ||
        row.opens == null ||
        !identical(_stack.last, source)) {
      return;
    }
    final level = MenuLevel(row.opens!, openerId: menuRowId(row));
    _mutateStack(() => _stack.add(level));
    if (_isDesktop) {
      _focusAfterNavigation();
      return;
    }
    _pushSubRoute(level);
  }

  FocusNode get _activeWrapper => (_isDesktop || _subRoutes.isEmpty)
      ? _wrapper
      : (_subWrappers[_stack.last] ?? _wrapper);

  void _pushSubRoute(MenuLevel level, {bool instantEntry = false}) {
    final nav = _navigator ?? Navigator.of(context, rootNavigator: true);
    late final KMenuSubSheetRoute route;
    route = KMenuSubSheetRoute(
      context,
      instantEntry: instantEntry,
      onPopped: () => _onSubRoutePopped(route, level),
      builder: (_) => _SubSheetHost(
        autofocus: !_keyboard,
        bindings: kMenuHeaderBindings(page: level.page, sub: true),
        onKey: _onKey,
        onMouseDown: () => _keyboard = false,
        onAttachNode: (node) => _subWrappers[level] = node,
        onDetachNode: (node) {
          if (identical(_subWrappers[level], node)) _subWrappers.remove(level);
        },
        child: ValueListenableBuilder<int>(
          valueListenable: _stackVersion,
          builder: (_, _, _) {
            final idx = _stack.indexOf(level);
            final childOpenerId = idx >= 0
                ? _stack.elementAtOrNull(idx + 1)?.openerId
                : null;
            return _panelForLevel(
              level,
              isSub: true,
              autofocus: _keyboard,
              openRowId: childOpenerId,
            );
          },
        ),
      ),
    );
    _subRoutes.add(route);
    unawaited(nav.push(route));
  }

  void _onSubRoutePopped(KMenuSubSheetRoute route, MenuLevel level) {
    final routeIdx = _subRoutes.indexOf(route);
    final dependent = routeIdx >= 0 && routeIdx + 1 < _subRoutes.length
        ? _subRoutes.sublist(routeIdx + 1)
        : const <KMenuSubSheetRoute>[];
    if (routeIdx >= 0) {
      _subRoutes.removeRange(routeIdx, _subRoutes.length);
    }
    for (final r in dependent) {
      r.suppressed = true;
    }
    if (dependent.isNotEmpty) {
      final nav = _navigator;
      if (nav != null && nav.mounted) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!nav.mounted) return;
          for (final r in dependent.reversed) {
            if (r.isActive) nav.removeRoute(r);
          }
        });
        WidgetsBinding.instance.scheduleFrame();
      }
    }
    if (!mounted || closing) return;
    final idx = _stack.indexOf(level);
    if (idx <= 0) return;
    final openerId = _stack[idx].openerId;
    _mutateStack(() => _stack.removeRange(idx, _stack.length));
    _focusAfterNavigation(_stack.last, openerId);
  }

  void _back() {
    if (_stack.length == 1 || closing || _overRunning) return;
    if (!_isDesktop && _subRoutes.isNotEmpty) {
      final topRoute = _subRoutes.last;
      final nav = _navigator ?? Navigator.of(context, rootNavigator: true);
      if (topRoute.isCurrent) {
        nav.pop();
        return;
      }
      if (topRoute.isActive) {
        topRoute.suppressed = true;
        _subRoutes.removeLast();
        nav.removeRoute(topRoute);
      } else {
        _subRoutes.removeLast();
      }
    }
    final openerId = _stack.last.openerId;
    _mutateStack(() => _stack.removeLast());
    _focusAfterNavigation(_stack.last, openerId);
  }

  /// Closes every route of this menu (all mobile sub-sheets plus the root
  /// route) in the same frame so every sheet starts exiting together.
  /// Returns true at most once per menu lifecycle (preserving audit 11-03).
  bool _closeMenu() {
    if (!mounted || closing) return false;
    final rootRoute = ModalRoute.of(context);
    if (rootRoute == null || !rootRoute.isActive) return false;
    if (_subRoutes.isNotEmpty) {
      final nav = _navigator ?? Navigator.of(context, rootNavigator: true);
      final routes = List<KMenuSubSheetRoute>.of(_subRoutes);
      _subRoutes.clear();
      if (_stack.length > 1) {
        _stack.removeRange(1, _stack.length);
      }
      for (final r in routes.reversed) {
        r.suppressed = true;
        if (r.isCurrent) {
          nav.pop();
        } else if (r.isActive) {
          nav.removeRoute(r);
        }
      }
    }
    return requestModalClose();
  }

  void _dismissSubRoutesFrom(int missingLevel) {
    final start = missingLevel - 1;
    if (start < 0 || start >= _subRoutes.length) return;
    final nav = _navigator ?? Navigator.of(context, rootNavigator: true);
    final doomed = _subRoutes.sublist(start);
    _subRoutes.removeRange(start, _subRoutes.length);
    for (final r in doomed.reversed) {
      r.suppressed = true;
      if (r.isCurrent) {
        nav.pop();
      } else if (r.isActive) {
        nav.removeRoute(r);
      }
    }
  }

  void _scheduleFormFactorSync() {
    if (_formFactorSyncScheduled) return;
    _formFactorSyncScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _formFactorSyncScheduled = false;
      if (!mounted || closing) return;
      final rootRoute = ModalRoute.of(context);
      if (rootRoute == null || !rootRoute.isActive) {
        _pendingMobileMirror = false;
        return;
      }
      final desktop = !kHostIsSheet(context);
      final nav = _navigator ?? Navigator.of(context, rootNavigator: true);
      if (desktop) {
        _pendingMobileMirror = false;
        if (_subRoutes.isEmpty) return;
        final routes = List<KMenuSubSheetRoute>.of(_subRoutes);
        _subRoutes.clear();
        for (final r in routes.reversed) {
          r.suppressed = true;
          if (r.isActive) nav.removeRoute(r);
        }
        setState(() {});
      } else {
        if (_stack.length <= 1 || _subRoutes.isNotEmpty) {
          _pendingMobileMirror = false;
          return;
        }
        if (!rootRoute.isCurrent) {
          _pendingMobileMirror = true;
          return;
        }
        _pendingMobileMirror = false;
        for (var i = 1; i < _stack.length; i++) {
          _pushSubRoute(_stack[i], instantEntry: true);
        }
      }
    });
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
      _dismissSubRoutesFrom(missing);
      _mutateStack(() => _stack.removeRange(missing, _stack.length));
      _focusMenu();
    });
  }

  void _focusMenu() {
    final gen = ++_navGeneration;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || closing || gen != _navGeneration) return;
      _activeWrapper.requestFocus();
    });
  }

  Iterable<MenuRowFocusNode> get _rows => _activeWrapper.descendants
      .whereType<MenuRowFocusNode>()
      .where((node) => node.canRequestFocus);

  bool _isTopLevelCurrent() {
    final rootRoute = ModalRoute.of(context);
    if (rootRoute == null || !rootRoute.isActive) return false;
    if (_isDesktop || _subRoutes.isEmpty) return rootRoute.isCurrent;
    return _subRoutes.last.isCurrent;
  }

  void _focusAfterNavigation([MenuLevel? level, Object? openerId]) {
    final gen = ++_navGeneration;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          closing ||
          gen != _navGeneration ||
          !_isTopLevelCurrent()) {
        return;
      }
      if (!_keyboard) {
        _activeWrapper.requestFocus();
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
        _activeWrapper.requestFocus();
        return;
      }
      if (!identical(level, _stack.last) || level.rowById(openerId) == null) {
        _activeWrapper.requestFocus();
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
    _activeWrapper.requestFocus();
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
      _activeWrapper.requestFocus();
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
      _activeWrapper.requestFocus();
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
    final onDisposed = widget.onDisposed;
    var deferDisposed = false;
    if (_subRoutes.isNotEmpty) {
      final routes = List<KMenuSubSheetRoute>.of(_subRoutes);
      _subRoutes.clear();
      final nav = _navigator;
      if (nav != null && nav.mounted) {
        deferDisposed = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (nav.mounted) {
            for (final r in routes.reversed) {
              r.suppressed = true;
              if (r.isActive) nav.removeRoute(r);
            }
            WidgetsBinding.instance.addPostFrameCallback((_) {
              onDisposed?.call();
            });
          } else {
            onDisposed?.call();
          }
        });
      }
    }
    _stackVersion.dispose();
    _wrapper.dispose();
    super.dispose();
    if (!deferDisposed) onDisposed?.call();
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
      if (focused.openTile case final open?) {
        _keyboard = true;
        open();
        return KeyEventResult.handled;
      }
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
    final rows = node.descendants.whereType<MenuRowFocusNode>().where(
      (n) => n.canRequestFocus,
    );
    if (rows.isEmpty) return KeyEventResult.ignored;
    final opener = rows.where((n) => n.openTile != null);
    final body = rows.where((n) => n.openTile == null);
    (down ? body.firstOrNull ?? rows.first : opener.lastOrNull ?? rows.last)
        .requestFocus();
    return KeyEventResult.handled;
  }

  bool _selectLevel(
    MenuLevel level, {
    required MenuLevel topAtBuild,
    bool requireCurrent = false,
  }) {
    if (!mounted || closing || _overRunning) return false;
    final rootRoute = ModalRoute.of(context);
    if (rootRoute == null || !rootRoute.isActive) return false;
    final idx = _stack.indexOf(level);
    if (idx < 0) return false;
    if (!_isDesktop) {
      if (!identical(level, _stack.last)) return false;
      if (requireCurrent) {
        final levelRoute = idx == 0
            ? rootRoute
            : _subRoutes.elementAtOrNull(idx - 1);
        return levelRoute != null && levelRoute.isCurrent;
      }
      return true;
    }
    if (requireCurrent && !rootRoute.isCurrent) return false;
    // A visible desktop parent may replace the branch it was displaying.
    // A second event from the same frame must not replace a newly opened one.
    if (!identical(topAtBuild, _stack.last)) return false;
    if (idx < _stack.length - 1) {
      _mutateStack(() => _stack.removeRange(idx + 1, _stack.length));
    }
    return true;
  }

  void _triggerHeader(
    MenuLevel level, {
    required MenuLevel topAtBuild,
    required bool viaKeyboard,
  }) {
    final tap = level.page.onHeaderTap;
    if (tap == null) return;
    if (_selectLevel(level, topAtBuild: topAtBuild, requireCurrent: true)) {
      tap(viaKeyboard);
    }
  }

  Widget _panelForLevel(
    MenuLevel level, {
    required bool isSub,
    required bool autofocus,
    Object? openRowId,
  }) {
    final page = level.page;
    final topAtBuild = _stack.last;

    bool selectLevel({bool requireCurrent = false}) => _selectLevel(
      level,
      topAtBuild: topAtBuild,
      requireCurrent: requireCurrent,
    );

    return KMenuPanel(
      key: level.panelKey,
      page: page,
      backTooltip: widget.backTooltip,
      onBack: isSub
          ? () {
              if (selectLevel(requireCurrent: true)) _back();
            }
          : null,
      onHeader: page.onHeaderTap == null
          ? null
          : () => _triggerHeader(
              level,
              topAtBuild: topAtBuild,
              viaKeyboard: _keyboard,
            ),
      onActivate: (effect) {
        if (selectLevel() && _closeMenu()) effect();
      },
      onStay: (effect) {
        if (selectLevel()) effect();
      },
      onRunOver: (run) {
        if (!selectLevel(requireCurrent: true)) return;
        _overRunning = true;
        unawaited(
          Future<bool>.sync(run)
              .then((done) {
                if (done && mounted) _closeMenu();
              })
              .whenComplete(() => _overRunning = false),
        );
      },
      onOpen: (row) {
        if (selectLevel(requireCurrent: true)) _push(level, row);
      },
      openRowId: openRowId,
      onAttachRowNode: level.attachRow,
      onDetachRowNode: level.detachRow,
      onOpenRowMissing: _schedulePruneIfNeeded,
      autofocus: autofocus,
    );
  }

  Widget _panel(BuildContext _, int index) {
    final level = _stack[index];
    final child = _stack.elementAtOrNull(index + 1);
    return _panelForLevel(
      level,
      isSub: index > 0,
      autofocus: index == 0 && widget.viaKeyboard,
      openRowId: child?.openerId,
    );
  }

  @override
  Widget build(BuildContext context) {
    _schedulePruneIfNeeded();
    final desktop = !kHostIsSheet(context);
    final previousDesktop = _lastDesktop;
    _lastDesktop = desktop;
    if (previousDesktop != null && previousDesktop != desktop) {
      _scheduleFormFactorSync();
    }
    final desktopSub = desktop && _stack.length > 1;
    // On desktop wait for any mobile sub-routes to be removed (and never mount
    // logical children during coordinated exit) so each MenuLevel.panelKey
    // stays unique in the tree.
    final visibleLevels = desktop && !closing && _subRoutes.isEmpty
        ? _stack
        : [_stack.first];
    final rootLevel = _stack.first;
    final topAtBuild = _stack.last;
    return PopScope(
      canPop: !desktopSub,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && desktopSub) _back();
      },
      child: CallbackShortcuts(
        bindings: kMenuHeaderBindings(
          page: rootLevel.page,
          sub: desktopSub,
          onTrigger: () => _triggerHeader(
            rootLevel,
            topAtBuild: topAtBuild,
            viaKeyboard: true,
          ),
        ),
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
                desktop: desktop,
                levels: visibleLevels,
                panel: _panel,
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

/// Hosts keyboard focus, arrow navigation and mouse tracking inside a mobile
/// [KMenuSubSheetRoute].
class _SubSheetHost extends StatefulWidget {
  const _SubSheetHost({
    required this.autofocus,
    required this.bindings,
    required this.onKey,
    required this.onMouseDown,
    required this.onAttachNode,
    required this.onDetachNode,
    required this.child,
  });

  final bool autofocus;
  final Map<ShortcutActivator, VoidCallback> bindings;
  final FocusOnKeyEventCallback onKey;
  final VoidCallback onMouseDown;
  final ValueChanged<FocusNode> onAttachNode;
  final ValueChanged<FocusNode> onDetachNode;
  final Widget child;

  @override
  State<_SubSheetHost> createState() => _SubSheetHostState();
}

class _SubSheetHostState extends State<_SubSheetHost> {
  final _node = FocusNode(debugLabel: 'KLayeredMenuSub', skipTraversal: true);

  @override
  void initState() {
    super.initState();
    widget.onAttachNode(_node);
  }

  @override
  void dispose() {
    widget.onDetachNode(_node);
    _node.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
    bindings: widget.bindings,
    child: Focus(
      focusNode: _node,
      autofocus: widget.autofocus,
      onKeyEvent: widget.onKey,
      child: Listener(
        onPointerDown: (event) {
          if (event.kind == PointerDeviceKind.mouse) widget.onMouseDown();
        },
        child: FocusTraversalGroup(child: widget.child),
      ),
    ),
  );
}
