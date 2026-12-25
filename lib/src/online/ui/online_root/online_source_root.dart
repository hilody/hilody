import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../../extension/state/extension_providers.dart';
import '../../../../l10n/gen/app_localizations.dart';
import '../../../plugins/state/plugin_store_providers.dart';
import '../../domain/contract/source_scripts.dart';
import '../../domain/source/source_list.dart';
import '../../state/browse/browse_key.dart';
import '../../state/browse/source_page_controller.dart';
import '../../state/browse/source_page_state.dart';
import '../../state/online_browse_providers.dart';
import '../../state/online_data_providers.dart';
import '../../state/source/cloud_kind_setting.dart';
import '../../state/source/online_sources_provider.dart';
import '../cloud/cloud_kinds.dart';
import '../cloud/page/cloud_page.dart';
import '../genre/online_genres_button.dart';
import '../sheet/online_sources_sheet.dart';
import '../source/source_page.dart';
import '../source/source_page_states.dart';
import 'no_source_page.dart';
import 'online_root_header.dart';
import 'online_search_root.dart';

final _log = Logger('online');

/// The Trực tuyến root: the header of the current source (🔍 and its icon)
/// over that source's body. Loading and a failed read show the bare frame;
/// no streaming plugin shows [NoSourcePage].
class OnlineSourceRoot extends ConsumerStatefulWidget {
  const OnlineSourceRoot({super.key});

  @override
  ConsumerState<OnlineSourceRoot> createState() => _OnlineSourceRootState();
}

class _OnlineSourceRootState extends ConsumerState<OnlineSourceRoot> {
  // Owned here, outside the body that is re-keyed per source, so it survives
  // a switch of source.
  final _sourcesFocus = FocusNode(debugLabel: 'online sources button');

  @override
  void dispose() {
    _sourcesFocus.dispose();
    super.dispose();
  }

  /// Takes focus back only when the sheet just closed: after it sent the user
  /// to another page, that page keeps the focus.
  Future<void> _openSheet() async {
    final result = await showOnlineSourcesSheet(context);
    if (mounted && result == SourcesSheetResult.closed) {
      _sourcesFocus.requestFocus();
    }
  }

  @override
  Widget build(BuildContext context) {
    final cloudKindName = ref.watch(cloudKindSettingProvider);
    final cloudKind = cloudKindName == null
        ? null
        : cloudKindOf(ref.watch(extensionRegistryProvider), cloudKindName);
    if (cloudKind != null) {
      return CloudPage(
        key: ValueKey(cloudKind),
        kind: cloudKind,
        onSources: _openSheet,
        sourcesFocus: _sourcesFocus,
      );
    }
    ref.listen(onlineSourcesProvider, (_, next) {
      if (next.hasError) {
        _log.warning('Reading the sources failed: ${next.error.runtimeType}');
      }
    });
    final view = ref.watch(onlineSourcesProvider).value;
    final title = AppLocalizations.of(context).onlineTitle;
    if (view == null) {
      return OnlineRootFrame(
        title: title,
        actions: const [],
        child: const SizedBox.shrink(),
      );
    }
    if (view.rows.isEmpty) {
      return NoSourcePage(onSources: _openSheet, focusNode: _sourcesFocus);
    }
    final current = view.rows
        .where((r) => r.installId == view.currentId)
        .firstOrNull;
    if (current == null) {
      // Sources exist but none is usable now (all locked): the sheet is the
      // way out.
      return OnlineRootFrame(
        title: title,
        actions: [
          OnlineSourcesButton(onPressed: _openSheet, focusNode: _sourcesFocus),
        ],
        child: const SizedBox.shrink(),
      );
    }
    return _CurrentSource(
      current: current,
      onSources: _openSheet,
      sourcesFocus: _sourcesFocus,
    );
  }
}

/// The frame and body of the current source, chosen by what its scripts
/// declare: `home` gives the source page, anything else the search root, and
/// while the scripts load only the bare frame (no flash of the search root).
class _CurrentSource extends ConsumerWidget {
  const _CurrentSource({
    required this.current,
    required this.onSources,
    required this.sourcesFocus,
  });

  final SourceRowData current;
  final VoidCallback onSources;
  final FocusNode sourcesFocus;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = current.installId;
    final scripts = ref.watch(onlineSourceScriptsProvider(id));
    final rowState = ref.watch(installedPluginProvider(id));
    final row = rowState.value;
    final declaresHome =
        scripts is SourceReady && scripts.scripts.capabilities.home;
    final BrowseKey? pageKey = declaresHome && row != null
        ? (
            installId: id,
            installedAt: row.installedAt,
            packageSha256: row.packageSha256,
          )
        : null;
    // Bare only while something is still loading; a `home` source whose row
    // is gone or failed to read falls back to the search root.
    final loading =
        scripts is SourceScriptsLoading ||
        (declaresHome && rowState.isLoading && row == null);
    // Reading it only when the page exists: it never creates a controller
    // for a source without `home`.
    final blocked =
        pageKey != null && ref.watch(sourcePageBlocksSearchProvider(pageKey));
    // The icon goes up here when no tab bar would carry it (one tab, or no
    // `home`), and never before the page knows how many tabs it has.
    final genres = genresInHeader(
      genre: ref.watch(
        onlineCapabilitiesProvider(id).select((c) => c?.genre ?? false),
      ),
      blocked: blocked,
      loading: loading,
      hasPage: pageKey != null,
      tabs: pageKey == null
          ? 0
          : ref.watch(
              sourcePageProvider(pageKey)
                  .select((s) => s is SourcePageReady ? s.tabs.length : 0),
            ),
    );
    final Widget body = pageKey != null
        ? SourcePage(
            key: ValueKey(pageKey),
            pageKey: pageKey,
            sourceName: current.name,
          )
        : loading
        ? const SizedBox.shrink()
        : OnlineSearchRoot(installId: id);
    return OnlineRootFrame(
      title: current.name,
      actions: [
        if (genres) OnlineGenresButton(installId: id),
        if (!blocked)
          OnlineSearchButton(installId: id, sourceName: current.name),
        OnlineSourcesButton(
          installId: id,
          sourceName: current.name,
          onPressed: onSources,
          focusNode: sourcesFocus,
        ),
      ],
      // A new key scrolls the body back to the top on a switch; a new
      // install generation re-keys the page itself (its own key).
      child: KeyedSubtree(key: ValueKey(id), child: body),
    );
  }
}
