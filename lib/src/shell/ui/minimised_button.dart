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
import 'panel_slide.dart';

/// The round button of the minimised web page, and the place its page shrinks
/// into. While the page is not minimised it keeps its room and loads its icon,
/// but is not painted, read, focused or touched.
class MinimisedButton extends ConsumerWidget {
  const MinimisedButton({super.key});

  static const double _icon = 28;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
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
          child: KFloatingBlock(
            borderRadius: KRadius.full,
            child: KIconButton(
              size: _icon,
              padding: const EdgeInsets.all((dockButton - _icon) / 2),
              tooltip: item.name,
              semanticLabel: detail == null
                  ? l10n.appMinimisedLabel(item.name)
                  : l10n.appMinimisedLabelDetail(item.name, detail),
              customSemanticsActions: {
                CustomSemanticsAction(label: l10n.pluginsWebCloseStrip): () {
                  final host = WebPageHost.maybeOf(context);
                  if (host != null) unawaited(host.close());
                },
              },
              onPressed: () => WebPageHost.maybeOf(context)?.expand(),
              child: PluginIcon(
                installId: item.id,
                kind: PluginKind.streaming,
                dimension: _icon,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
