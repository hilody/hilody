import 'package:material_ui/material_ui.dart';

import '../k_icon_button_scope.dart';
import '../../tokens/k_shape.dart';
import '../../tokens/k_space.dart';
import '../k_focus_ring.dart';
import 'k_seek_style_card_body.dart';
import 'k_seek_style_card_strip.dart';

export 'k_seek_style_card_parts.dart'
    show seekStyleOptionsSize, seekStyleStarSize;

/// Distance of the keyboard ring from the card edge, on top of its 2 px.
const double _ringOffset = 2;

/// Where a [KSeekStyleCard] puts its mark and name.
enum KSeekStyleCardLook {
  /// The framed card of a grid: the tick badge in its corner.
  card,

  /// A 5:2 framed picture with the name and the mark under it (a row of
  /// choices, and the grid of all of them).
  tile,

  /// The full picture card with the mark under it instead of in its corner.
  markBelow,
}

/// One choice card: a [preview] picture (in a lighter well in the seek style
/// look), a [title] and a one-line [caption].
///
/// Seek style look ([customisable] true): the chosen card ([selected]) has a
/// 2 px `primary` border, a tick badge in its top-right corner and a ⚙ mark at
/// the end of its title line. [fallback] puts a passive ★ before the title.
/// Both marks are pictures, never buttons: the whole card is the one button and
/// nothing inside it takes focus. The title is one line with an ellipsis at
/// every text scale ([fullPicture] cards wrap it instead).
///
/// Plain look ([customisable] false): no ⚙, no ★, no top-right badge, no well
/// (the picture lies directly on a `surface` card); a tick at the end of the
/// name line, a 1 px `outlineVariant` border while not chosen, and a name that
/// wraps freely.
///
/// With [fullPicture] the seek style look draws the picture as wide as the
/// card, with no well and no ⚙, on `surface` with an `outlineVariant` border
/// while not chosen.
///
/// A card that is not [enabled] is dimmed, cannot be tapped or focused, and its
/// [caption] says why.
///
/// An [unreadable] card keeps its place in the grid and looks like the others
/// except for the error border, tile and caption.
///
/// Semantics: one container node (selected, in a mutually exclusive group, tap
/// action). Its hint joins [selectedHint] (while [selected]), [fallbackLabel]
/// (while [fallback]) and [caption], in that order.
class KSeekStyleCard extends StatefulWidget {
  const KSeekStyleCard({
    super.key,
    required this.preview,
    required this.title,
    required this.selected,
    required this.onTap,
    this.onLongPress,
    this.status,
    this.caption,
    this.customisable = true,
    this.fullPicture = false,
    this.enabled = true,
    this.focusNode,
    this.fallback = false,
    this.fallbackLabel,
    this.selectedHint,
    this.unreadable = false,
    this.look = KSeekStyleCardLook.card,
    this.semanticLabel,
  }) : assert(
         !fallback || fallbackLabel != null,
         'a ★ needs the words a screen reader says for it',
       ),
       assert(
         customisable || !fallback,
         'the plain look has no ★: it belongs to the seek style look',
       ),
       assert(
         customisable || !unreadable,
         'the plain look has no unreadable state: it belongs to the seek '
         'style look',
       ),
       assert(
         customisable || status == null,
         'the plain look has no status line: it belongs to the seek style look',
       ),
       assert(
         customisable || onLongPress == null,
         'only customisable cards open customisation on long press',
       );

  final KSeekStyleCardLook look;

  /// Spoken instead of [title] (a row says the position too).
  final String? semanticLabel;

  final Widget preview;
  final String title;

  /// Optional one-line semantic state under the title (e.g. "Có bản mới",
  /// "Không đọc được"); omitted when null.
  final String? status;
  final String? caption;
  final bool selected;

  /// True (default): the seek style page look, a ⚙ on the chosen card, a tick
  /// badge top-end and no border while not chosen; tapping the chosen card
  /// again opens its options. False: a plain preview choice, no ⚙, a
  /// [KCheckMark] at the end of the name line, a 1 px `outlineVariant` border
  /// while not chosen (2 px `primary` and a bold name when chosen).
  final bool customisable;

  /// The preview is a picture that fills the card's width: no well around it
  /// and no ⚙ on the chosen card (it has no options).
  final bool fullPicture;

  /// False: a choice that is not available here.
  final bool enabled;

  /// Tap, Enter or Space on the card.
  final VoidCallback onTap;

  /// Long press on the card (e.g. open customisation without selecting).
  final VoidCallback? onLongPress;

  /// Focus of the card itself (a group keeps one per card for arrow keys).
  final FocusNode? focusNode;

  /// This card is the style shown while a track has no waveform.
  final bool fallback;

  /// Spoken for the ★ ("Kiểu dự phòng"). Needed with [fallback].
  final String? fallbackLabel;

  /// Spoken while [selected] ("{kiểu}, đang dùng. Chạm để tuỳ chỉnh").
  final String? selectedHint;

  /// The style cannot be read (a broken plugin): an `error` 55 % border, an
  /// error tile with an error icon instead of [preview], and the [caption] in
  /// the `error` colour. The card stays a button; the caller decides what a
  /// tap does.
  final bool unreadable;

  @override
  State<KSeekStyleCard> createState() => _KSeekStyleCardState();
}

class _KSeekStyleCardState extends State<KSeekStyleCard> {
  FocusNode? _own;
  late FocusNode _node = widget.focusNode ?? (_own = FocusNode());
  bool _hovered = false;
  bool _pressed = false;

  @override
  void initState() {
    super.initState();
    _node.addListener(_onFocus);
  }

  @override
  void didUpdateWidget(KSeekStyleCard old) {
    super.didUpdateWidget(old);
    final next = widget.focusNode ?? (_own ??= FocusNode());
    if (next != _node) {
      _node.removeListener(_onFocus);
      _node = next;
      _node.addListener(_onFocus);
    }
  }

  @override
  void dispose() {
    _node.removeListener(_onFocus);
    _own?.dispose();
    super.dispose();
  }

  // Fires when primary focus enters or leaves the card (the ring follows it).
  void _onFocus() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final selected = widget.selected;
    final enabled = widget.enabled;
    final overlay = _pressed ? 0.10 : (_hovered ? 0.08 : 0.0);
    return Semantics(
      container: true,
      selected: selected,
      enabled: enabled ? null : false,
      inMutuallyExclusiveGroup: true,
      focusable: enabled,
      focused: _node.hasPrimaryFocus,
      label: widget.semanticLabel ?? widget.title,
      hint: [
        if (selected && widget.selectedHint != null) widget.selectedHint!,
        if (widget.fallback) widget.fallbackLabel!,
        if (widget.status != null) widget.status!,
        if (widget.caption != null) widget.caption!,
      ].join('. '),
      onTap: enabled ? widget.onTap : null,
      onLongPress: enabled ? widget.onLongPress : null,
      child: switch (widget.look) {
        KSeekStyleCardLook.card => _ringed(
          _pressable(_framed(scheme, selected, enabled, overlay)),
        ),
        KSeekStyleCardLook.markBelow => _pressable(
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _ringed(_framed(scheme, selected, enabled, overlay)),
              const SizedBox(height: KSpace.x2),
              SeekStyleMarkLine(selected: selected),
            ],
          ),
        ),
        KSeekStyleCardLook.tile => _pressable(
          SeekStyleTile(
            preview: widget.preview,
            title: widget.title,
            status: widget.status,
            selected: selected,
            fallback: widget.fallback,
            unreadable: widget.unreadable,
            overlay: overlay,
            ring: _ringed,
          ),
        ),
      },
    );
  }

  // The ring is a sibling, not a wrapper: it appears and disappears with
  // focus without rebuilding the card body.
  Widget _ringed(Widget child) => Stack(
    fit: StackFit.passthrough,
    clipBehavior: Clip.none,
    children: [
      child,
      Positioned.fill(
        child: IgnorePointer(
          child: KFocusRing(
            focused: _node.hasPrimaryFocus,
            radius: KRadius.lg,
            inset: 2 + _ringOffset,
            child: const SizedBox.expand(),
          ),
        ),
      ),
    ],
  );

  Widget _pressable(Widget child) {
    final enabled = widget.enabled;
    return MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : MouseCursor.defer,
      onEnter: enabled ? (_) => setState(() => _hovered = true) : null,
      onExit: (_) => setState(() => _hovered = false),
      child: KIconButtonScope(
        child: Actions(
          actions: {
            ActivateIntent: CallbackAction<ActivateIntent>(
              onInvoke: (_) {
                widget.onTap();
                return null;
              },
            ),
          },
          // One traversal unit per card: Tab walks card to card.
          child: FocusTraversalGroup(
            child: Focus(
              focusNode: _node,
              canRequestFocus: enabled,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: enabled
                    ? (_) => setState(() => _pressed = true)
                    : null,
                onTapUp: (_) => setState(() => _pressed = false),
                onTapCancel: () => setState(() => _pressed = false),
                onTap: enabled ? widget.onTap : null,
                onLongPress: !enabled || widget.onLongPress == null
                    ? null
                    : () {
                        setState(() => _pressed = false);
                        Feedback.forLongPress(context);
                        widget.onLongPress!();
                      },
                child: child,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _framed(
    ColorScheme scheme,
    bool selected,
    bool enabled,
    double overlay,
  ) => DecoratedBox(
    decoration: ShapeDecoration(
      color: Color.alphaBlend(
        scheme.onSurface.withValues(alpha: overlay),
        // A full picture card sits in a sheet of
        // `surfaceContainerLow`: it needs its own edge.
        widget.customisable && !widget.fullPicture
            ? scheme.surfaceContainerLow
            : scheme.surface,
      ),
      shape: RoundedRectangleBorder(
        borderRadius: KRadius.lg,
        side: BorderSide(
          color: selected
              ? scheme.primary
              : widget.unreadable
              ? scheme.error.withValues(alpha: 0.55)
              : widget.customisable && !widget.fullPicture
              ? const Color(0x00000000)
              : scheme.outlineVariant,
          width: selected || widget.customisable ? 2 : 1,
        ),
      ),
    ),
    child: SeekStyleCardBody(
      preview: widget.preview,
      title: widget.title,
      status: widget.status,
      caption: widget.caption,
      customisable: widget.customisable,
      fullPicture: widget.fullPicture,
      markBelow: widget.look == KSeekStyleCardLook.markBelow,
      enabled: enabled,
      selected: selected,
      fallback: widget.fallback,
      unreadable: widget.unreadable,
    ),
  );
}
