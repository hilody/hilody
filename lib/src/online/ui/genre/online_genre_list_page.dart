import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/ui/detail/detail_header.dart';
import '../../../library/ui/selection/selection_inset.dart';
import '../../../plugins/state/plugin_store_providers.dart';
import '../../state/browse/browse_key.dart';
import '../../state/genre/genre_list_controller.dart';
import '../../state/genre/genre_list_state.dart';
import '../detail/detail_failure_views.dart';
import '../search/online_locations.dart';
import '../search/online_source_gate.dart';
import '../states/readable_width.dart';
import 'genre_list_slivers.dart';

/// The Thể loại page of one install: the genres of its `genre.js`, grouped
/// as the plugin gave them. The source gate sends the user to the online
/// root when the plugin is gone.
class OnlineGenreListPage extends StatelessWidget {
  const OnlineGenreListPage({super.key, required this.installId});

  final String installId;

  @override
  Widget build(BuildContext context) => OnlineSourceGate(
    installId: installId,
    builder: (context, sourceName) =>
        _Loaded(installId: installId, sourceName: sourceName),
  );
}

class _Loaded extends ConsumerWidget {
  const _Loaded({required this.installId, required this.sourceName});

  final String installId;
  final String sourceName;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final row = ref.watch(installedPluginProvider(installId)).value;
    if (row == null) return const SizedBox.shrink();
    final BrowseKey key = (
      installId: installId,
      installedAt: row.installedAt,
      packageSha256: row.packageSha256,
    );
    final state = ref.watch(onlineGenreListProvider(key));
    final controller = ref.read(onlineGenreListProvider(key).notifier);
    final l10n = AppLocalizations.of(context);
    final title = l10n.onlineGenresTitle;
    // A failed first load leaves the header with the back button only.
    final failed = state is GenreListFailed || state is GenreListNeedsConfig;
    return DetailFrame(
      title: failed ? '' : title,
      titleInContent: false,
      fallback: OnlineLocations.root,
      child: ReadableWidth(
        child: switch (state) {
          GenreListLoading() => CustomScrollView(
            slivers: genreListSkeletonSlivers(context, l10n.onlineLoading),
          ),
          GenreListNeedsConfig(:final fieldTitles) => DetailNeedsConfigView(
            installId: installId,
            sourceName: sourceName,
            fieldTitles: fieldTitles,
          ),
          GenreListFailed(:final failure, :final retryAt, :final span) =>
            DetailFailedView(
              failure: failure,
              name: title,
              installId: installId,
              sourceName: sourceName,
              retryAt: retryAt,
              span: span,
              onRetry: () => unawaited(controller.retry()),
            ),
          GenreListLoaded(:final list) => CustomScrollView(
            slivers: [
              ...genreGroupSlivers(context, installId, list),
              const SelectionInsetSliver(),
            ],
          ),
        },
      ),
    );
  }
}
