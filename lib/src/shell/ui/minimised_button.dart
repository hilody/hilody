import 'dart:async';

import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/gen/app_localizations.dart';
import '../state/minimised_items.dart';
import 'dock_geometry.dart';
import 'minimised_cards.dart';
import 'minimised_look.dart';
import 'panel_slide.dart';

/// The round button of the minimised things, and the place their pages shrink
/// into. It shows the last one; from two it wears their number and opens their
/// cards. While none is minimised it keeps its room and loads its icon, but is
/// not painted, read, focused or touched.
class MinimisedButton extends ConsumerStatefulWidget {
  const MinimisedButton({super.key});

  @override
  ConsumerState<MinimisedButton> createState() => _MinimisedButtonState();
}

class _MinimisedButtonState extends ConsumerState<MinimisedButton> {
  static const double _icon = 28;

  /// How long the name shows beside the button after the page has shrunk.
  static const _nameTime = Duration(seconds: 2);

  static const double _nameWidth = 200;

  static const double _badgeInset = 3;

  final _node = FocusNode(debugLabel: 'minimised button');
  Timer? _unname;

  /// The name beside the button, and whose it is.
  ({MinimisedKind kind, String text})? _named;

  /// Shows the name of what has just shrunk into the button, and takes it
  /// away once that thing is no longer minimised.
  void _onItems(List<MinimisedItem> before, List<MinimisedItem> items) {
    final landed = items
        .where(
          (i) =>
              i.minimised &&
              !before.any(
                (b) => b.kind == i.kind && b.id == i.id && b.minimised,
              ),
        )
        .lastOrNull;
    if (landed != null) {
      _name(landed);
    } else if (!items.any((i) => i.kind == _named?.kind && i.minimised)) {
      _name(null);
    }
  }

  /// Not with animations off, nor with a screen reader, which reads the
  /// button.
  void _name(MinimisedItem? item) {
    _unname?.cancel();
    final named =
        item == null ||
            MediaQuery.disableAnimationsOf(context) ||
            MediaQuery.accessibleNavigationOf(context)
        ? null
        : (
            kind: item.kind,
            text: minimisedName(AppLocalizations.of(context), item),
          );
    if (named != null) {
      _unname = Timer(_nameTime, () => setState(() => _named = null));
    }
    if (named != _named) setState(() => _named = named);
  }

  @override
  void dispose() {
    _unname?.cancel();
    _node.dispose();
    super.dispose();
  }

  void _showCards() => showMinimisedCards(context, returnFocus: _node);

  @override
  Widget build(BuildContext context) {
    ref.listen(
      minimisedItemsProvider,
      (before, items) => _onItems(before ?? const [], items),
    );
    final count = ref.watch(
      minimisedItemsProvider.select(
        (items) => items.where((i) => i.minimised).length,
      ),
    );
    final item = ref.watch(
      minimisedItemsProvider.select(
        (items) =>
            items.where((i) => i.minimised).lastOrNull ?? items.lastOrNull,
      ),
    );
    if (item == null) return const SizedBox.square(dimension: dockButton);
    final l10n = AppLocalizations.of(context);
    final many = count > 1;
    final name = minimisedName(l10n, item);
    final detail = minimisedDetail(l10n, item);
    final label = many
        ? l10n.appMinimisedCount(count)
        : detail == null
        ? l10n.appMinimisedLabel(name)
        : l10n.appMinimisedLabelDetail(name, detail);
    final reach = minimisedReachOf(context);
    final named = _named;
    return PanelSlide(
      // The name is drawn outside the button's box, over what is beside it,
      // so it takes no touch and no room.
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          KMorphTarget(
            child: Visibility(
              visible: item.minimised,
              maintainSize: true,
              maintainAnimation: true,
              maintainState: true,
              child: Stack(
                children: [
                  KContextRegion(
                    // The button's own hold opens them, with its buzz.
                    longPressOpens: false,
                    onOpen: (_) => _showCards(),
                    child: KFloatingBlock(
                      borderRadius: KRadius.full,
                      child: KIconButton(
                        focusNode: _node,
                        size: _icon,
                        padding: const EdgeInsets.all((dockButton - _icon) / 2),
                        tooltip: many ? label : name,
                        semanticLabel: label,
                        customSemanticsActions: {
                          CustomSemanticsAction(
                            label: l10n.appMinimisedShowCards,
                          ): _showCards,
                          if (!many)
                            CustomSemanticsAction(
                              label: minimisedCloseLabel(l10n, item.kind),
                            ): () =>
                                closeMinimised(reach, item.kind),
                        },
                        onPressed: many
                            ? _showCards
                            : () => openMinimised(reach, item.kind),
                        onLongPress: _showCards,
                        child: MinimisedIcon(item, dimension: _icon),
                      ),
                    ),
                  ),
                  if (many)
                    PositionedDirectional(
                      top: _badgeInset,
                      end: _badgeInset,
                      child: IgnorePointer(
                        ignoring: false,
                        child: ExcludeSemantics(
                          child: KCoverNumberBadge(number: count, top: true),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          PositionedDirectional(
            end: dockButton + KSpace.x2,
            top: 0,
            bottom: 0,
            child: ExcludeSemantics(
              child: Center(
                widthFactor: 1,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: _nameWidth),
                  child: AnimatedSwitcher(
                    duration: KMotion.fast,
                    child: named == null
                        ? const SizedBox.shrink()
                        : _Name(named.text),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Name extends StatelessWidget {
  const _Name(this.name);

  final String name;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.surfaceContainerHighest,
      borderRadius: KRadius.sm,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: KSpace.x3,
          vertical: KSpace.x2,
        ),
        child: Text(
          name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.labelLarge,
        ),
      ),
    );
  }
}
