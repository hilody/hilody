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

  final _node = FocusNode(debugLabel: 'minimised button');

  @override
  void dispose() {
    _node.dispose();
    super.dispose();
  }

  void _showCards() => showMinimisedCards(context, returnFocus: _node);

  @override
  Widget build(BuildContext context) {
    final item = ref.watch(
      minimisedItemsProvider.select(
        (items) =>
            items.where((i) => i.minimised).lastOrNull ?? items.lastOrNull,
      ),
    );
    if (item == null) return const SizedBox.square(dimension: dockButton);
    final l10n = AppLocalizations.of(context);
    final detail = item.status == MinimisedStatus.gone
        ? l10n.pluginsWebTapReload
        : item.detail;
    return PanelSlide(
      child: KMorphTarget(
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
                tooltip: item.name,
                semanticLabel: detail == null
                    ? l10n.appMinimisedLabel(item.name)
                    : l10n.appMinimisedLabelDetail(item.name, detail),
                customSemanticsActions: {
                  CustomSemanticsAction(label: l10n.appMinimisedShowCards):
                      _showCards,
                  CustomSemanticsAction(label: l10n.pluginsWebClosePage): () {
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
    );
  }
}
