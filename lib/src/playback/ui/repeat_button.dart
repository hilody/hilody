import 'dart:async';

import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart' hide RepeatMode;

import '../../../l10n/gen/app_localizations.dart';
import '../domain/repeat_mode.dart';
import '../state/playback_providers.dart';
import '../state/playback_settings_providers.dart';
import '../state/queue_view_provider.dart';
import 'repeat_menu.dart';

/// The repeat button: a tap steps through off → all → one → off (from a
/// counted repeat or a reshuffled one it goes to off); a hold, a right click,
/// the Menu key or Shift+F10 open the repeat menu and never step. Its icon and
/// tooltip show the active mode and, under a counted repeat, the plays left.
/// Lit (primary colour and dot) unless the queue stops at its end; disabled
/// while the queue is empty. It watches the repeat fields only, so playback
/// progress does not rebuild it.
class RepeatButton extends ConsumerStatefulWidget {
  const RepeatButton({
    super.key,
    this.padding,
    this.iconSize,
    this.menuAbove = false,
    this.onMenuOpen,
    this.onMenuClose,
  });

  /// Around the glyph; the default of `KToggleIconButton` when null.
  final EdgeInsetsGeometry? padding;

  /// Glyph size; the default of `KToggleIconButton` when null.
  final double? iconSize;

  /// Opens the menu above the button (when there is room) instead of below.
  final bool menuAbove;

  /// Called when the button opens its menu, and, once per call, [onMenuClose]
  /// when that menu is gone again: closed by a choice, a tap outside, Esc or
  /// Back, or taken with the button when it leaves the tree. For a host that
  /// must stay put while the menu is open (a header that would hide).
  final VoidCallback? onMenuOpen;
  final VoidCallback? onMenuClose;

  @override
  ConsumerState<RepeatButton> createState() => _RepeatButtonState();
}

class _RepeatButtonState extends ConsumerState<RepeatButton> {
  final _menu = MenuController();

  /// Number the counted row arms with while no count runs.
  int _draft = 1;

  /// Whether [RepeatButton.onMenuOpen] was called and its close is still owed.
  bool _held = false;

  void _hold() {
    if (_held) return;
    _held = true;
    widget.onMenuOpen?.call();
  }

  void _release() {
    if (!_held) return;
    _held = false;
    widget.onMenuClose?.call();
  }

  void _openMenu() {
    if (_menu.isOpen) return;
    _hold();
    _menu.open();
  }

  @override
  void dispose() {
    _release();
    super.dispose();
  }

  /// A press while the menu is open closes it, as it always did; otherwise it
  /// steps the mode.
  void _cycle() {
    if (_menu.isOpen) {
      _menu.close();
      return;
    }
    unawaited(ref.read(playerControllerProvider).cycleRepeat());
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final storedMode = ref.watch(repeatSettingProvider);
    final (empty, viewMode, times, stopped) = ref.watch(
      queueViewProvider.select((v) {
        final q = v.value;
        return (
          q == null || q.length == 0,
          q?.repeat,
          q?.repeatTimes ?? 0,
          q?.stopped ?? true,
        );
      }),
    );
    final mode = viewMode ?? storedMode;
    final counting = !empty && times > 0;
    if (empty && _menu.isOpen) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _menu.isOpen) _menu.close();
      });
    }

    return KEdgeInsetMenu(
      controller: _menu,
      color: scheme.surfaceContainerHighest,
      above: widget.menuAbove,
      // The rows exist only while the menu is open: their end is the close.
      menu: _MenuLifetime(
        onGone: _release,
        child: RepeatMenuRows(
          mode: mode,
          times: counting ? times : 0,
          stopped: stopped || empty,
          draft: _draft,
          onMode: (m) {
            _menu.close();
            ref.read(playerControllerProvider).setRepeat(m);
          },
          onCount: (n) {
            if (empty) return;
            _menu.close();
            ref.read(playerControllerProvider).setRepeatTimes(n);
          },
          onStep: (n) {
            if (empty) return;
            if (counting) {
              ref.read(playerControllerProvider).setRepeatTimes(n);
            } else {
              setState(() => _draft = n);
            }
          },
        ),
      ),
      // Right click, Menu key and Shift+F10 open the menu; the hold is the
      // button's own (with its haptic).
      // Its own semantics group. The region's gesture handler sits above the
      // button's node; without a group boundary that node is re-parented
      // when a sibling's semantics change (a header fading out while a snack
      // bar goes), and the semantics tree asserts `!child.attached`.
      // Shown by `translate_entry_test`, "right-click and T toggle
      // translation", with this wrapper removed.
      builder: (context, controller, _) => Semantics(
        container: true,
        child: KContextRegion(
          longPressOpens: false,
          onOpen: (_) {
            if (!empty) _openMenu();
          },
          child: KToggleIconButton(
            iconWidget: KRepeatIcon(
              glyph: counting ? KRepeatGlyph.counted : repeatGlyph(mode),
              count: counting ? times : 0,
            ),
            active: counting || mode != RepeatMode.off,
            iconSize: widget.iconSize,
            padding:
                widget.padding ??
                const EdgeInsets.symmetric(horizontal: KSpace.x2),
            tooltip: repeatLabel(l10n, mode, counting ? times : 0),
            onPressed: empty ? null : _cycle,
            onLongPress: _openMenu,
            customSemanticsActions: {
              CustomSemanticsAction(label: l10n.playbackRepeatAllModes):
                  _openMenu,
            },
          ),
        ),
      ),
    );
  }
}

/// Tells [onGone] when it leaves the tree. The menu's rows are built only
/// while the menu is open, so this is the moment it closed, whichever way.
class _MenuLifetime extends StatefulWidget {
  const _MenuLifetime({required this.onGone, required this.child});

  final VoidCallback onGone;
  final Widget child;

  @override
  State<_MenuLifetime> createState() => _MenuLifetimeState();
}

class _MenuLifetimeState extends State<_MenuLifetime> {
  @override
  void dispose() {
    widget.onGone();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
