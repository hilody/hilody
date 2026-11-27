import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../search/online_locations.dart';
import '../search/online_source_gate.dart';
import '../search/open_results.dart';
import 'recent_search_list.dart';

/// Body of the root page of a search-only source: the recent searches. The
/// source's root page places it (the header is the root page's own). A row
/// opens its results; ↖ opens the input page with the query in the box.
class OnlineSearchRoot extends ConsumerWidget {
  const OnlineSearchRoot({super.key, required this.installId});

  final String installId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return OnlineSourceGate(
      installId: installId,
      builder: (context, source) {
        final desktop = FormFactor.of(context) == FormFactor.desktop;
        return SingleChildScrollView(
          padding: EdgeInsets.symmetric(
            horizontal: desktop ? KLayout.gutterDesktop : 0,
          ),
          child: RecentSearchList(
            sourceName: source,
            onOpen: (q) => openResults(context, ref, installId, q),
            onFill: (q) => context.push(OnlineLocations.input(installId, q: q)),
          ),
        );
      },
    );
  }
}
