import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/gen/app_localizations.dart';
import '../state/minimised_items.dart';
import 'dock_geometry.dart';
import 'minimised_layer.dart';
import 'minimised_look.dart';

/// Fans the minimised things out of the button at [context], over the whole
/// app. Does nothing while something already lies over its route. The future
/// ends when the fan has gone.
Future<void> showMinimisedFan(
  BuildContext context, {
  required FocusNode returnFocus,
}) {
  // Taken now: the fan's route is not below the host in the tree.
  final reach = minimisedReachOf(context);
  // Where the button stands, as distances that hold in the fan's own route.
  final over =
      Navigator.of(context, rootNavigator: true).context.findRenderObject()!
          as RenderBox;
  final box = context.findRenderObject()! as RenderBox;
  final button = box.localToGlobal(Offset.zero, ancestor: over) & box.size;
  final end = Directionality.of(context) == TextDirection.ltr
      ? over.size.width - button.right
      : button.left;
  final bottom = over.size.height - button.bottom;
  final count = reach.container
      .read(minimisedItemsProvider)
      .where((i) => i.minimised)
      .length;
  return showMinimisedLayer(
    context,
    returnFocus: returnFocus,
    scrim: KModalScrim.of(Theme.of(context).colorScheme, KModalScrim.dim),
    duration: KMotion.duration(context, MinimisedFan._duration(count)),
    pageBuilder: (_, animation, _) =>
        _Fan(reach: reach, end: end, bottom: bottom, animation: animation),
    // The icons come in one by one, by themselves.
    transitionBuilder: (_, _, _, child) => child,
  );
}

class _Fan extends ConsumerStatefulWidget {
  const _Fan({
    required this.reach,
    required this.end,
    required this.bottom,
    required this.animation,
  });

  final MinimisedReach reach;
  final double end;
  final double bottom;
  final Animation<double> animation;

  @override
  ConsumerState<_Fan> createState() => _FanState();
}

class _FanState extends ConsumerState<_Fan> with MinimisedLayer<_Fan> {
  @override
  MinimisedReach get reach => widget.reach;

  // With one thing left a tap on the button opens it.
  @override
  int get least => 2;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Another route came over it: the fan would be back when that one goes.
    if (route?.isCurrent == false) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) leave();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    watchItems();
    return Semantics(
      scopesRoute: true,
      namesRoute: true,
      explicitChildNodes: true,
      label: AppLocalizations.of(context).appMinimisedCount(items.length),
      child: MinimisedFan(
        items: items,
        end: widget.end,
        bottom: widget.bottom,
        animation: widget.animation,
        onOpen: open,
        onClose: leave,
      ),
    );
  }
}

/// The icons over the minimised button, with their names, and the ✕ on it.
/// Outside them it takes no touch.
class MinimisedFan extends StatelessWidget {
  const MinimisedFan({
    super.key,
    required this.items,
    required this.end,
    required this.bottom,
    required this.animation,
    required this.onOpen,
    required this.onClose,
  });

  static const double _closeIcon = 24;
  static const double _circle = 52;

  /// Six rows; more scroll.
  static const double _height = 6 * _circle + 5 * KSpace.x2;

  static Duration _duration(int count) =>
      KMotion.normal + KMotion.stagger * (count - 1);

  /// Newest last: it stands nearest the button.
  final List<MinimisedItem> items;

  /// The button's distance from the end and the bottom of the screen.
  final double end;
  final double bottom;

  final Animation<double> animation;
  final void Function(MinimisedKind kind) onOpen;
  final VoidCallback onClose;

  /// The part of [animation] in which the row [fromNearest] comes in.
  Animation<double> _shown(int fromNearest) {
    final total = _duration(items.length).inMicroseconds;
    final start = KMotion.stagger * fromNearest;
    return animation.drive(
      CurveTween(
        curve: Interval(
          start.inMicroseconds / total,
          (start + KMotion.normal).inMicroseconds / total,
          curve: Curves.easeOut,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      PositionedDirectional(
        top: MediaQuery.paddingOf(context).top,
        bottom: bottom + dockButton,
        start: 0,
        end: 0,
        child: Align(
          alignment: AlignmentDirectional.bottomEnd,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxHeight: _height + KSpace.x4 + KSpace.x3,
            ),
            // The scroll view takes the touches between two rows: a tap there
            // is a tap on the ground.
            child: GestureDetector(
              excludeFromSemantics: true,
              onTap: onClose,
              child: SingleChildScrollView(
                reverse: true,
                // Inside the scroll view, or the shadows are cut.
                padding: EdgeInsetsDirectional.fromSTEB(
                  KSpace.x4,
                  KSpace.x4,
                  end + (dockButton - _circle) / 2,
                  KSpace.x3,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  spacing: KSpace.x2,
                  children: [
                    for (final (index, item) in items.indexed)
                      _FanRow(
                        key: ValueKey((item.kind, item.id)),
                        item: item,
                        shown: _shown(items.length - 1 - index),
                        autofocus: index == items.length - 1,
                        onTap: () => onOpen(item.kind),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
      PositionedDirectional(
        end: end,
        bottom: bottom,
        child: FadeTransition(
          opacity: animation,
          child: KFloatingBlock(
            borderRadius: KRadius.full,
            child: KIconButton(
              icon: KIcons.close,
              size: _closeIcon,
              padding: const EdgeInsets.all((dockButton - _closeIcon) / 2),
              tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
              onPressed: onClose,
            ),
          ),
        ),
      ),
    ],
  );
}

/// The name and the icon of one thing, as one target.
class _FanRow extends StatelessWidget {
  const _FanRow({
    super.key,
    required this.item,
    required this.shown,
    required this.autofocus,
    required this.onTap,
  });

  /// How far a row rises, and the size it grows from.
  static const double _rise = 24;
  static const double _from = 0.72;

  /// The widest a name gets, in ems.
  static const double _nameEms = 16;

  final MinimisedItem item;
  final Animation<double> shown;
  final bool autofocus;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);
    final style = theme.textTheme.labelLarge;
    final name = Text(
      minimisedName(l10n, item),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: style,
    );
    final row = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: MediaQuery.textScalerOf(context).scale(14) * _nameEms,
            ),
            // A pill at one line; a wrapped name stays inside its corners.
            child: KFloatingBlock(
              borderRadius: KRadius.xl,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: KSpace.x3,
                  vertical: KSpace.x2,
                ),
                // Only what waits for the user is said; it wraps rather than
                // being cut away with the name.
                child: item.status == MinimisedStatus.needsUser
                    ? Wrap(
                        spacing: KSpace.x1,
                        children: [
                          name,
                          Text(
                            '· ${l10n.appMinimisedNeedsUser}',
                            style: style?.copyWith(
                              color: theme.colorScheme.primary,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      )
                    : name,
              ),
            ),
          ),
        ),
        const KGap(KSpace.x2),
        KFloatingBlock(
          borderRadius: KRadius.full,
          child: SizedBox.square(
            dimension: MinimisedFan._circle,
            child: Center(child: MinimisedIcon(item, dimension: 28)),
          ),
        ),
      ],
    );
    return FadeTransition(
      opacity: shown,
      child: AnimatedBuilder(
        animation: shown,
        builder: (_, child) => Transform.translate(
          offset: Offset(0, _rise * (1 - shown.value)),
          child: Transform.scale(
            scale: _from + (1 - _from) * shown.value,
            alignment: AlignmentDirectional.centerEnd,
            child: child,
          ),
        ),
        child: MergeSemantics(
          child: Semantics(
            button: true,
            label: minimisedLabel(l10n, item),
            child: Material(
              type: MaterialType.transparency,
              child: KFocusInkWell(
                borderRadius: KRadius.full,
                autofocus: autofocus,
                onTap: onTap,
                child: ExcludeSemantics(child: row),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
