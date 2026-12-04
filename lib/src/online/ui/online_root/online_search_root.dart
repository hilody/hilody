import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../library/ui/selection/selection_inset.dart';
import '../../../plugins/state/plugin_store_providers.dart';
import '../search/online_locations.dart';
import '../search/online_source_gate.dart';
import '../search/open_results.dart';
import '../states/online_failure_band.dart';
import 'recent_search_list.dart';

/// Body of the root page of a search-only source: the recent searches, or,
/// while a required setting of the plugin is empty, the needs-config strip
/// instead of them. The source's root page places it (the header is the root
/// page's own). A row opens its results; ↖ opens the input page with the
/// query in the box.
class OnlineSearchRoot extends ConsumerWidget {
  const OnlineSearchRoot({super.key, required this.installId});

  final String installId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Loading or unreadable settings are "unknown": the history shows.
    final missing = ref
        .watch(pluginConfigStatusProvider(installId))
        .value
        ?.missingRequired;
    return OnlineSourceGate(
      installId: installId,
      builder: (context, source) {
        final desktop = FormFactor.of(context) == FormFactor.desktop;
        final gutter = desktop ? KLayout.gutterDesktop : KLayout.gutterMobile;
        if (missing != null && missing.isNotEmpty) {
          return CustomScrollView(
            slivers: [
              SliverPadding(
                padding: EdgeInsets.all(gutter),
                sliver: SliverToBoxAdapter(
                  child: OnlineFailureBand.needsConfig(
                    installId: installId,
                    sourceName: source,
                    fieldTitles: [for (final f in missing) f.title],
                  ),
                ),
              ),
              const SelectionInsetSliver(),
            ],
          );
        }
        return CustomScrollView(
          slivers: [
            SliverPadding(
              padding: EdgeInsets.symmetric(horizontal: desktop ? gutter : 0),
              sliver: SliverToBoxAdapter(
                child: RecentSearchList(
                  sourceName: source,
                  onOpen: (q) =>
                      openResults(context, ref, installId, q, viaInput: true),
                  onFill: (q) =>
                      context.push(OnlineLocations.input(installId, q: q)),
                ),
              ),
            ),
            const SelectionInsetSliver(),
          ],
        );
      },
    );
  }
}
