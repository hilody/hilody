import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../extension/state/extension_providers.dart';
import '../../../../library/state/cloud/browse/cloud_browse_providers.dart';
import '../../../../library/state/cloud/browse/cloud_search_controller.dart';
import '../../../../library/state/cloud/browse/folder_browse_controller.dart';
import '../../../../library/state/cloud/cloud_account_states_impl.dart';
import '../../../../library/ui/browse/page_layer_scope.dart';
import '../../../../library/ui/browse/library_list_scaffold.dart';
import '../../../../platform/domain/network_cost.dart';
import '../../../../platform/state/network_cost_provider.dart';
import '../account_sheet.dart';
import '../cloud_kinds.dart';
import '../cloud_routes.dart';
import '../accounts/account_status_band.dart';
import '../folder/folder_cloud_body.dart';
import '../folder/folder_search_results.dart' show folderSearchBusy;
import '../library/library_cloud_body.dart';
import 'cloud_lock_gate.dart';
import 'cloud_page_header.dart';
import 'cloud_page_states.dart';
import 'cloud_search_field.dart';

/// Reactive stream of the device's current [NetworkCostLevel].
final cloudNetworkLevelProvider = StreamProvider.autoDispose<NetworkCostLevel>((
  ref,
) {
  final cost = ref.watch(networkCostProvider);
  final controller = StreamController<NetworkCostLevel>();
  final sub = cost.changes.listen(controller.add, onError: controller.addError);
  controller.add(cost.current);
  ref.onDispose(() {
    unawaited(sub.cancel());
    unawaited(controller.close());
  });
  return controller.stream;
});

/// Root page of the Online tab when a cloud kind ([CloudKind]) is active.
///
/// Renders the shared chrome (header, search bar, account switcher, empty /
/// offline / account-error / server-busy states) and selects the content body
/// statically from the source's traits.
class CloudPage extends ConsumerStatefulWidget {
  const CloudPage({
    super.key,
    required this.kind,
    required this.onSources,
    required this.sourcesFocus,
  });

  final CloudKind kind;
  final VoidCallback onSources;
  final FocusNode sourcesFocus;

  @override
  ConsumerState<CloudPage> createState() => _CloudPageState();
}

class _CloudPageState extends ConsumerState<CloudPage> {
  final _search = TextEditingController();
  final _accountButtonKey = GlobalKey();
  String _query = '';
  bool _reissueScheduled = false;
  final _escLayer = FocusNode(debugLabel: 'cloud search layer');

  @override
  void dispose() {
    _search.dispose();
    _escLayer.dispose();
    super.dispose();
  }

  NotifierProvider<CloudSearchController, CloudSearchState>
  get _searchProvider => switch (widget.kind.traits.browseView) {
    CloudBrowseView.library => cloudLibrarySearchProvider(widget.kind.name),
    CloudBrowseView.folder => cloudFolderSearchProvider(widget.kind.name),
  };

  void _onQueryChanged(String value) {
    setState(() => _query = value);
    _ask(value);
  }

  /// Searches [query], in the open folder when the source can. Only reads a
  /// folder list already there: making one would ask the server.
  void _ask(String query) {
    String? folderId;
    final browser = folderBrowseControllerProvider(widget.kind.name);
    if (widget.kind.traits.searchesOpenFolder && ref.read(browser.exists)) {
      final uid = ref.read(viewedCloudAccountProvider(widget.kind.name))?.uid;
      final state = ref.read(browser);
      if (state.accountUid == uid) folderId = state.currentFolderId;
    }
    ref.read(_searchProvider.notifier).setQuery(query, folderId: folderId);
  }

  void _clearSearch() {
    _search.clear();
    _onQueryChanged('');
  }

  void _retryOffline() {
    ref.invalidate(cloudNetworkLevelProvider);
    if (_query.trim().isNotEmpty) _ask(_query);
  }

  Future<void> _retryAccount(CloudAccountView account) async {
    await retryCloudAccount(ref, account.uid);
    if (!mounted) return;
    if (_query.trim().isNotEmpty) _ask(_query);
  }

  /// The name of the folder the search stays in, null for the whole account.
  String? _watchSearchedFolder(String uid) {
    final kind = widget.kind;
    if (!kind.traits.searchesOpenFolder || watchCloudLocked(ref, kind.name)) {
      return null;
    }
    final browser = folderBrowseControllerProvider(kind.name);
    if (!ref.read(browser.exists)) {
      // The body of this frame makes it; watching it here would start a read
      // while the body is not shown.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && ref.read(browser.exists)) setState(() {});
      });
      return null;
    }
    return ref.watch(
      browser.select(
        (s) => s.accountUid == uid ? s.trail.lastOrNull?.name : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final kind = widget.kind;
    // Keep the auto-disposed search controller alive while this page is mounted
    // so setQuery from a blank state is not disposed before results mount.
    ref.listen(_searchProvider, (_, _) {});
    ref.listen<(String, String?, String?)?>(
      viewedCloudAccountProvider(kind.name).select(
        (account) => account == null
            ? null
            : (account.uid, account.root, account.account),
      ),
      (prev, next) {
        if (prev != null &&
            next != null &&
            prev != next &&
            _query.trim().isNotEmpty &&
            !_reissueScheduled) {
          _reissueScheduled = true;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            _reissueScheduled = false;
            if (mounted && _query.trim().isNotEmpty) _ask(_query);
          });
        }
      },
    );

    final accountsAsync = ref.watch(cloudAccountsProvider);
    if (accountsAsync.hasError && !accountsAsync.hasValue) {
      final l10n = AppLocalizations.of(context);
      return CloudPageHeader(
        kind: kind,
        onSources: widget.onSources,
        sourcesFocus: widget.sourcesFocus,
        child: Padding(
          padding: EdgeInsets.all(libraryGutter(context)),
          child: KInlineNotice(
            icon: KIcons.warning,
            message: l10n.libraryLoadFailed,
            actionLabel: l10n.onlineRetry,
            onAction: () => ref.invalidate(cloudAccountsProvider),
          ),
        ),
      );
    }

    final allAccounts = accountsAsync.value;
    if (allAccounts == null) {
      return CloudPageHeader(
        kind: kind,
        onSources: widget.onSources,
        sourcesFocus: widget.sourcesFocus,
        child: const SizedBox.shrink(),
      );
    }

    final kindAccounts = [
      for (final account in allAccounts)
        if (account.kind == kind.name) account,
    ];
    if (kindAccounts.isEmpty) {
      return CloudPageHeader(
        kind: kind,
        onSources: widget.onSources,
        sourcesFocus: widget.sourcesFocus,
        child: watchCloudLocked(ref, kind.name)
            ? CloudLockedView(kind: kind)
            : CloudEmptyAccountsView(
                kind: kind,
                onAddAccount: () =>
                    context.push<void>('${kind.accountsPath}/add'),
              ),
      );
    }

    final viewed = ref.watch(viewedCloudAccountProvider(kind.name));
    if (viewed == null) {
      return CloudPageHeader(
        kind: kind,
        onSources: widget.onSources,
        sourcesFocus: widget.sourcesFocus,
        child: const SizedBox.shrink(),
      );
    }

    ref.listen(cloudStatusProvider(viewed.uid), (before, now) {
      if (before?.value?.phase == SyncPhase.failed &&
          now.value?.phase != SyncPhase.failed &&
          now.value?.phase != SyncPhase.needsLogin) {
        _readFailedAgain(kind.name, viewed.uid);
      }
    });
    ref.listen(cloudNetworkLevelProvider, (before, now) {
      if (before?.value == NetworkCostLevel.offline &&
          now.hasValue &&
          now.value != NetworkCostLevel.offline) {
        _readFailedAgain(kind.name, viewed.uid);
      }
    });
    final netLevel =
        ref.watch(cloudNetworkLevelProvider).value ??
        ref.read(networkCostProvider).current;
    final offline = netLevel == NetworkCostLevel.offline;
    final status =
        ref.watch(cloudStatusProvider(viewed.uid)).value ??
        (ref.read(cloudSyncProvider.exists)
            ? ref.read(cloudSyncProvider).status(viewed.uid)
            : const CloudSyncStatus(SyncPhase.idle));

    void openAccounts() => unawaited(
      showCloudAccountSheet(
        context,
        ref,
        kind: kind,
        anchor: _accountButtonKey,
        kindAccounts: kindAccounts,
        viewedUid: viewed.uid,
      ),
    );
    // Watching the folder while signed out would keep its refused read alive.
    final folderName = status.phase == SyncPhase.needsLogin
        ? null
        : _watchSearchedFolder(viewed.uid);
    final page = CloudPageHeader(
      kind: kind,
      // A locked page offers managing the accounts only, not switching.
      hold: watchCloudLocked(ref, kind.name)
          ? null
          : (
              label: AppLocalizations.of(context)
                  .onlineSourcesSwitchAccount(kind.shortTitle(context)),
              run: openAccounts,
            ),
      onSources: widget.onSources,
      sourcesFocus: widget.sourcesFocus,
      child: CloudLockGate(
        kind: kind,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            CloudSearchField(
              kind: kind,
              accountName: viewed.name,
              folderName: folderName,
              controller: _search,
              accountButtonKey: _accountButtonKey,
              enabled: !offline,
              onChanged: _onQueryChanged,
              onOpenAccounts: openAccounts,
            ),
            Expanded(
              child: _body(
                context,
                kind: kind,
                viewed: viewed,
                offline: offline,
                status: status,
              ),
            ),
          ],
        ),
      ),
    );
    // Esc (and Back) clear the search before they leave the page.
    return PageLayerScope(
      // A hidden search has nothing for Back to clear.
      active: _query.trim().isNotEmpty && !watchCloudLocked(ref, kind.name),
      closeTop: () {
        _clearSearch();
        return true;
      },
      focusNode: _escLayer,
      child: page,
    );
  }

  /// The account or the network answers again: a folder that failed with no row is read again,
  /// and a next page that failed under rows is asked again. The rows stay.
  void _readFailedAgain(String kind, String uid) {
    final browser = folderBrowseControllerProvider(kind);
    if (!ref.read(browser.exists)) return;
    final state = ref.read(browser);
    if (state.accountUid != uid || state.loading) return;
    if (state.folders.isEmpty && state.files.isEmpty) {
      if (state.error != null || state.offline) {
        unawaited(ref.read(browser.notifier).refresh());
      }
    } else if ((state.offline || state.loadMoreFailed) &&
        // A limited server has its own countdown.
        state.error?.kind != SourceErrorKind.rateLimited) {
      unawaited(ref.read(browser.notifier).loadMore());
    }
  }

  Widget _body(
    BuildContext context, {
    required CloudKind kind,
    required CloudAccountView viewed,
    required bool offline,
    required CloudSyncStatus status,
  }) {
    final browser = folderBrowseControllerProvider(kind.name);
    if (offline) {
      // Nothing else holds the open folder while its list is off the screen.
      // Not there yet: listening would start a read.
      if (ref.read(browser.exists)) ref.listen(browser, (_, _) {});
      return CloudOfflineView(onRetry: _retryOffline);
    }
    if (status.phase == SyncPhase.needsLogin) {
      return CloudNeedsLoginView(
        kind: kind,
        accountName: viewed.name,
        onSignIn: () => openCloudAccountPage(context, kind.name, viewed.uid),
      );
    }
    // A failure that may pass does not cover search results, a folder that was
    // walked into or rows on screen.
    final error = status.error;
    final keptBrowse =
        status.phase == SyncPhase.failed &&
        kind.traits.browseView == CloudBrowseView.folder &&
        error != null &&
        keepsRowsOn(error) &&
        (_query.trim().isNotEmpty ||
            // Not there yet: nothing is shown, and asking would start a read.
            ref.read(browser.exists) &&
                ref.watch(
                  browser.select(
                    (s) =>
                        s.accountUid == viewed.uid &&
                        (s.trail.isNotEmpty ||
                            s.folders.isNotEmpty ||
                            s.files.isNotEmpty),
                  ),
                ));
    // A scan that could not run leaves a list from the Library as it was.
    final keptList =
        (status.phase == SyncPhase.failed ||
            status.phase == SyncPhase.waitingUnmetered) &&
        kind.traits.browseView == CloudBrowseView.folder &&
        kind.entry.rootIsLibrary &&
        ref.watch(browser.select((s) => (s.currentFolderId, s.loading))).$1 !=
            null &&
        ref.read(browser.notifier).listsFromLibrary;
    final keptNotice = keptBrowse || keptList;
    if (status.phase == SyncPhase.failed && !keptNotice) {
      return CloudUnreachableView(
        kind: kind,
        accountName: viewed.name,
        error: status.error,
        retriesItself: true,
        onRetry: ref.watch(cloudSourceBlockProvider(kind.name)) != null
            ? null
            : () => unawaited(_retryAccount(viewed)),
        onSignInAgain: ref.watch(cloudSourceBlockProvider(kind.name)) != null
            ? null
            : () => signInCloudAccountAgain(context, kind, viewed),
      );
    }
    final syncBusy = status.phase == SyncPhase.rateLimited;
    final content = switch (kind.traits.browseView) {
      CloudBrowseView.library => LibraryCloudBody(
        kind: kind,
        account: viewed,
        query: _query,
      ),
      CloudBrowseView.folder => FolderCloudBody(
        kind: kind,
        account: viewed,
        query: _query,
        onClearSearch: _clearSearch,
        busyNoticeShown: syncBusy,
      ),
    };
    // A source with its own words for a limited list shows that strip instead
    // of this one about the scan. Locked, nothing reads the list.
    final listSpeaks =
        syncBusy &&
        kind.traits.browseView == CloudBrowseView.folder &&
        kind.entry.busyTexts != null &&
        !watchCloudLocked(ref, kind.name) &&
        (_query.trim().isEmpty
            ? ref.watch(
                folderBrowseControllerProvider(
                  kind.name,
                ).select((s) => s.error?.kind == SourceErrorKind.rateLimited),
              )
            : ref.watch(
                _searchProvider.select((s) => folderSearchBusy(s) != null),
              ));
    // Always a column: the strip coming and going must not rebuild the body,
    // which would drop its countdown and reload again.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (keptNotice) AccountStatusBand(account: viewed, status: status),
        if (syncBusy && !listSpeaks)
          CloudServerBusyNotice(kind: kind, accountName: viewed.name),
        Expanded(child: content),
      ],
    );
  }
}
