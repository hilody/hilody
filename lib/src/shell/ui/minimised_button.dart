import 'dart:async';

import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/gen/app_localizations.dart';
import '../../plugins/domain/package/plugin_kind.dart';
import '../../screens/plugins/common/plugin_icon.dart';
import '../../screens/plugins/web/web_page_host.dart';
import '../state/minimised_items.dart';
import 'dock_geometry.dart';
import 'minimised_cards.dart';
import 'minimised_look.dart';
import 'panel_slide.dart';

/// The round button of the minimised web page, and the place its page shrinks
/// into. While the page is not minimised it keeps its room and loads its icon,
/// but is not painted, read, focused or touched.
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

  final _node = FocusNode(debugLabel: 'minimised button');
  Timer? _unname;
  var _named = false;

  /// Shows the name once something has shrunk into the button. Not with
  /// animations off, nor with a screen reader, which reads the button.
  void _onMinimised(bool minimised) {
    _unname?.cancel();
    final named =
        minimised &&
        !MediaQuery.disableAnimationsOf(context) &&
        !MediaQuery.accessibleNavigationOf(context);
    if (named) {
      _unname = Timer(_nameTime, () => setState(() => _named = false));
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
      minimisedItemsProvider.select((items) => items.any((i) => i.minimised)),
      (_, minimised) => _onMinimised(minimised),
    );
    final item = ref.watch(
      minimisedItemsProvider.select(
        (items) =>
            items.where((i) => i.minimised).lastOrNull ?? items.lastOrNull,
      ),
    );
    if (item == null) return const SizedBox.square(dimension: dockButton);
    final l10n = AppLocalizations.of(context);
    final name = minimisedName(l10n, item);
    final detail = item.status == MinimisedStatus.gone
        ? l10n.pluginsWebTapReload
        : item.detail;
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
              child: KContextRegion(
                // The button's own hold opens them, with its buzz.
                longPressOpens: false,
                onOpen: (_) => _showCards(),
                child: KFloatingBlock(
                  borderRadius: KRadius.full,
                  child: KIconButton(
                    focusNode: _node,
                    size: _icon,
                    padding: const EdgeInsets.all((dockButton - _icon) / 2),
                    tooltip: name,
                    semanticLabel: detail == null
                        ? l10n.appMinimisedLabel(name)
                        : l10n.appMinimisedLabelDetail(name, detail),
                    customSemanticsActions: {
                      CustomSemanticsAction(label: l10n.appMinimisedShowCards):
                          _showCards,
                      CustomSemanticsAction(
                        label: l10n.pluginsWebClosePage,
                      ): () {
                        final host = WebPageHost.maybeOf(context);
                        if (host != null) unawaited(host.close());
                      },
                    },
                    onPressed: () => WebPageHost.maybeOf(context)?.expand(),
                    onLongPress: _showCards,
                    child: PluginIcon(
                      installId: item.id,
                      kind: PluginKind.streaming,
                      dimension: _icon,
                    ),
                  ),
                ),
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
                    child: _named ? _Name(name) : const SizedBox.shrink(),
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
