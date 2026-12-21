import 'package:flutter/services.dart';
import 'package:flutter/semantics.dart';
import 'package:material_ui/material_ui.dart';

import '../../icons/k_icons.dart';
import '../../tokens/k_icon_size.dart';
import '../../tokens/k_motion.dart';
import '../../tokens/k_shape.dart';
import '../../tokens/k_space.dart';
import '../k_focus_ring.dart';
import '../k_icon_button_pulse.dart';
import 'k_folder_header_path.dart';

/// What the open level is; decides the icon at the top (no parent).
enum KFolderKind { folder, internal, sdCard, usb, cloud }

/// Where the header sits; decides the width of the icon slot.
enum KFolderHeaderPlace {
  /// The Folders tab (56 dp icon slot).
  tab,

  /// Inside the folder picker sheet or dialog (40 dp slot, so the icon lines
  /// up with the icons of the rows below).
  picker,
}

/// Two-line header of an open folder: [parentPath] (small, start-ellipsis)
/// over [title] (big, end-ellipsis), after an icon.
///
/// Looks like a `KIconButton`, never with a fill: hover turns the icon to
/// `onSurface`, a press dims the whole row to half and fades back, keyboard
/// focus draws a 2 px `primary` ring. With [onUp] the icon is a folder with
/// an up arrow and a tap goes one level up; without it (the top) the row is
/// not a button and a tap does nothing. [onJump] (long press, Shift+F10 or
/// the context-menu key, a custom semantics action) opens "go to folder".
///
/// The row is at least 56 dp tall and grows with the text scale. Without
/// [parentPath] the title is centred vertically.
class KFolderHeader extends StatefulWidget {
  const KFolderHeader({
    super.key,
    required this.title,
    this.parentPath,
    this.kind = KFolderKind.folder,
    this.place = KFolderHeaderPlace.tab,
    this.onUp,
    this.onJump,
    this.semanticLabel,
    this.upHint,
    this.jumpLabel,
    this.focusNode,
  });

  /// The open folder, one line, ellipsis at the end.
  final String title;

  /// Parents of the open folder, already joined with " › ". One line,
  /// ellipsis at the start so the nearest parent stays visible.
  final String? parentPath;

  final KFolderKind kind;
  final KFolderHeaderPlace place;

  /// One level up. Null at the top.
  final VoidCallback? onUp;

  /// "Go to folder". Null where there is no such place.
  final VoidCallback? onJump;

  /// Spoken text; callers join with ", " (never "›"). Defaults to [title].
  final String? semanticLabel;

  /// Spoken hint of the tap ("go to the parent folder").
  final String? upHint;

  /// Spoken name of the [onJump] action, also the long-press hint.
  final String? jumpLabel;

  /// Lets the host move keyboard focus to the header (after a level change).
  final FocusNode? focusNode;

  @override
  State<KFolderHeader> createState() => _KFolderHeaderState();
}

class _JumpIntent extends Intent {
  const _JumpIntent();
}

class _KFolderHeaderState extends State<KFolderHeader>
    with SingleTickerProviderStateMixin {
  late final KIconButtonPulse _pulse = KIconButtonPulse(
    vsync: this,
    onChanged: () {
      if (mounted) setState(() {});
    },
  );
  bool _hovered = false;
  bool _ring = false;

  bool get _canUp => widget.onUp != null;
  bool get _interactive => _canUp || widget.onJump != null;

  @override
  void didUpdateWidget(KFolderHeader old) {
    super.didUpdateWidget(old);
    if (!_canUp) {
      _pulse.reset();
      _hovered = false;
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  void _release() =>
      _pulse.release(reduceMotion: MediaQuery.disableAnimationsOf(context));

  IconData get _icon {
    if (_canUp) return KIcons.folderUp;
    return switch (widget.kind) {
      KFolderKind.folder ||
      KFolderKind.internal ||
      KFolderKind.usb => KIcons.folders,
      KFolderKind.sdCard => KIcons.sdCard,
      KFolderKind.cloud => KIcons.cloud,
    };
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final picker = widget.place == KFolderHeaderPlace.picker;
    final path = widget.parentPath;
    final hasPath = path != null && path.isNotEmpty;
    final iconColor = _hovered && _canUp
        ? scheme.onSurface
        : scheme.onSurfaceVariant;
    final instant = MediaQuery.disableAnimationsOf(context);
    final jump = widget.onJump;
    final jumpLabel = widget.jumpLabel;

    final row = Padding(
      padding: picker
          ? const EdgeInsetsDirectional.fromSTEB(
              KSpace.x4,
              KSpace.x1,
              KSpace.x6,
              KSpace.x1,
            )
          : const EdgeInsets.symmetric(
              horizontal: KSpace.x2,
              vertical: KSpace.x1,
            ),
      child: Row(
        children: [
          SizedBox(
            width: picker ? KSpace.x8 : 56,
            height: KSpace.x8,
            child: Center(
              child: TweenAnimationBuilder<Color?>(
                tween: ColorTween(end: iconColor),
                duration: instant ? Duration.zero : KMotion.fast,
                curve: KMotion.emphasized,
                builder: (context, color, _) =>
                    Icon(_icon, size: KIconSize.lg, color: color),
              ),
            ),
          ),
          const SizedBox(width: KSpace.x3),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (hasPath)
                  KFolderHeaderPath(
                    text: path,
                    style: text.bodySmall!.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                Text(
                  widget.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: text.titleMedium!.copyWith(
                    fontWeight: FontWeight.w700,
                    color: scheme.onSurface,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );

    Widget body = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 56),
      child: Align(alignment: AlignmentDirectional.centerStart, child: row),
    );
    body = Opacity(opacity: 1 - 0.5 * _pulse.value, child: body);
    body = KFocusRing(focused: _ring, radius: KRadius.xs, child: body);

    body = FocusableActionDetector(
      enabled: _interactive,
      focusNode: widget.focusNode,
      mouseCursor: _canUp ? SystemMouseCursors.click : MouseCursor.defer,
      shortcuts: const {
        SingleActivator(LogicalKeyboardKey.f10, shift: true): _JumpIntent(),
        SingleActivator(LogicalKeyboardKey.contextMenu): _JumpIntent(),
      },
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            widget.onUp?.call();
            return null;
          },
        ),
        _JumpIntent: CallbackAction<_JumpIntent>(
          onInvoke: (_) {
            widget.onJump?.call();
            return null;
          },
        ),
      },
      onShowFocusHighlight: (v) {
        if (_ring != v) setState(() => _ring = v);
      },

      // Not onShowHoverHighlight: it stays silent in a dialog opened with the
      // mouse, where ModalFocusPolicy hides the focus highlight.
      child: MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: _canUp ? (_) => _pulse.press() : null,
          onTapUp: _canUp ? (_) => _release() : null,
          onTapCancel: _canUp ? _release : null,
          onTap: widget.onUp,
          onLongPress: jump == null
              ? null
              : () {
                  Feedback.forLongPress(context);
                  jump();
                },
          child: body,
        ),
      ),
    );

    return Semantics(
      container: true,
      button: _canUp,
      liveRegion: true,
      label: widget.semanticLabel ?? widget.title,
      onTap: widget.onUp,
      onTapHint: widget.upHint,
      onLongPress: jump,
      onLongPressHint: jumpLabel,
      customSemanticsActions: jump != null && jumpLabel != null
          ? {CustomSemanticsAction(label: jumpLabel): jump}
          : null,
      child: ExcludeSemantics(child: body),
    );
  }
}
