import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/domain/browse/song_scope.dart';
import '../../../library/state/browse/song_list_providers.dart';
import '../../../library/ui/browse/library_list_scaffold.dart'
    show libraryGutter;
import '../../../library/ui/selection/selection_inset.dart';
import '../../../online/ui/online_root/recent_search_list.dart';
import '../search_routes.dart';
import 'local_search_view.dart';
import 'search_history_record.dart';

/// Recent searches on the mobile root.
const _rootHistoryLimit = 5;

/// `/search`: the whole search on desktop; on mobile a search bar over the
/// recent searches, each opening the search screen.
class SearchPage extends ConsumerWidget {
  const SearchPage({super.key});

  void _find(BuildContext context, {String? query, bool fill = false}) {
    unawaited(
      context.push(
        Uri(
          path: searchFindPath,
          queryParameters: query == null
              ? null
              : {'q': query, if (fill) 'fill': '1'},
        ).toString(),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (FormFactor.of(context) == FormFactor.desktop) {
      return const LocalSearchView();
    }
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final emptyLibrary =
        ref.watch(songCountProvider(const SongScope.all())).value == 0;
    return Column(
      children: [
        Padding(
          padding: EdgeInsets.symmetric(horizontal: libraryGutter(context)),
          child: PageHeader(title: l10n.navSearch),
        ),
        if (emptyLibrary)
          Expanded(
            child: KEmpty(
              aboveDock: true,
              icon: KIcons.search,
              message: l10n.emptySearch,
            ),
          )
        else
          Expanded(
            child: CustomScrollView(
              slivers: [
                SliverPadding(
                  padding: const EdgeInsets.all(KSpace.x4),
                  sliver: SliverToBoxAdapter(
                    child: Semantics(
                      button: true,
                      child: Material(
                        color: scheme.surfaceContainerHigh,
                        borderRadius: KRadius.xl,
                        child: InkWell(
                          borderRadius: KRadius.xl,
                          onTap: () => _find(context),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(minHeight: 56),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: KSpace.x4,
                              ),
                              child: Row(
                                spacing: KSpace.x3,
                                children: [
                                  Icon(
                                    KIcons.search,
                                    color: scheme.onSurfaceVariant,
                                  ),
                                  Expanded(
                                    child: Text(
                                      l10n.searchFieldHint,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodyLarge
                                          ?.copyWith(
                                            color: scheme.onSurfaceVariant,
                                          ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                SliverToBoxAdapter(
                  child: RecentSearchList(
                    sourceName: '',
                    emptyIcon: KIcons.search,
                    emptyMessage: l10n.emptySearch,
                    limit: _rootHistoryLimit,
                    showAllLabel: l10n.searchShowAll,
                    onShowAll: () => _find(context),
                    onOpen: (q) {
                      recordSearch(ref, q);
                      _find(context, query: q);
                    },
                    onFill: (q) => _find(context, query: q, fill: true),
                  ),
                ),
                const SelectionInsetSliver(),
              ],
            ),
          ),
      ],
    );
  }
}
