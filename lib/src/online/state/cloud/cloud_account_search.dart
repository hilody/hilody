import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_source_api/hilody_source_api.dart';

import '../../../extension/state/extension_providers.dart';
import '../../../library/data/cloud/browse/folder_browse_service.dart';
import '../../../library/data/cloud/browse/library_browse_service.dart';
import '../../../library/state/cloud/browse/cloud_browse_lookup.dart';
import '../../../library/state/cloud/browse/cloud_browse_services.dart';
import '../../../library/state/cloud/browse/cloud_search_controller.dart';
import '../../../library/state/cloud/cloud_accounts_providers.dart';
import '../search/search_lifecycle.dart';

typedef CloudAccountSearchKey = ({String kind, String uid, String query});

/// One query searched in one cloud account, viewed or not. It is the search of
/// the Cloud page on a runner and services of this account, without the
/// debounce: the query was sent. A source of folders that cannot search its
/// server is searched on the device and asks it nothing. Results are kept 5
/// minutes. Off screen the run under way is cancelled, and asked again on
/// return; so is a refused sign-in that was renewed meanwhile.
///
// Here and not under `library/`: it keeps results with [SearchLifecycle].
final class CloudAccountSearch extends CloudSearchController {
  CloudAccountSearch(this.key) : super(key.kind, CloudSearchSurface.library);

  final CloudAccountSearchKey key;
  late CloudSearchSurface _surface;
  late LibraryBrowseService _library;
  late FolderBrowseService _folder;
  late String? _uid;

  @override
  CloudSearchSurface get surface => _surface;

  @override
  LibraryBrowseService get libraryService => _library;

  @override
  FolderBrowseService get folderService => _folder;

  @override
  String? watchAccount() {
    _surface = CloudSearchSurface.library;
    // Only what makes it another account: a scan time does not.
    final live = ref.watch(
      cloudAccountsProvider.select(
        (accounts) => accounts.value
            ?.where((a) => a.uid == key.uid && a.kind == key.kind)
            .map((a) => (a.root, a.account))
            .firstOrNull,
      ),
    );
    final blocked = ref.watch(cloudSourceBlockProvider(key.kind)) != null;
    if (live == null || blocked) return _uid = null;
    final runner = ref.watch(cloudAccountRunnerProvider(key.uid));
    final view = cloudSourceTraitsOf(ref, key.kind)?.browseView;
    if (view == CloudBrowseView.folder) _surface = CloudSearchSurface.folder;
    _library = newLibraryBrowseService(ref, runner);
    _folder = newFolderBrowseService(ref, key.kind, runner);
    return _uid = key.uid;
  }

  @override
  CloudSearchState build() {
    final life = SearchLifecycle(() => ref.keepAlive());
    ref
      ..onDispose(life.dispose)
      ..onCancel(() {
        life.cancelled();
        if (life.interrupted != SearchLoad.none) cancelRun();
      })
      ..onResume(() => _resume(life));
    super.build();
    // A failure or a spinner is never kept, nor what stood in for an answer.
    listenSelf((_, next) {
      life.inFlight = switch (next) {
        CloudSearchLoading() => SearchLoad.first,
        CloudSearchLibraryResults(loadingMoreSongs: true) ||
        CloudSearchFolderResults(loadingMore: true) => SearchLoad.next,
        _ => SearchLoad.none,
      };
      next is CloudSearchLibraryResults ||
              next is CloudSearchFolderResults && next.serverError == null
          ? life.hold()
          : life.release();
    });
    if (_uid == null) return const CloudSearchIdle();
    life.inFlight = SearchLoad.first;
    scheduleMicrotask(() {
      // Left before it started: [_resume] starts it.
      if (ref.mounted && life.visible) unawaited(refresh(key.query));
    });
    return CloudSearchLoading(key.query);
  }

  void _resume(SearchLifecycle life) {
    final load = life.resumed();
    scheduleMicrotask(() {
      if (!ref.mounted) return;
      if (!life.visible) return life.keepInterrupted(load);
      if (load == SearchLoad.first) unawaited(refresh(key.query));
      if (load == SearchLoad.next) unawaited(restartPage());
      if (ref.read(cloudBrowseAuthProvider).isNeedsLogin(key.uid)) return;
      const refused = SourceErrorKind.authFailed;
      switch (state) {
        case CloudSearchFailure(error: SourceError(kind: refused)):
          unawaited(refresh(key.query));
        case CloudSearchLibraryResults(
              loadMoreError: SourceError(kind: refused),
            ) ||
            CloudSearchFolderResults(loadMoreError: SourceError(kind: refused)):
          unawaited(loadMore());
        default:
      }
    });
  }
}

/// Keyed by the query as sent: trimmed and not empty.
final cloudAccountSearchProvider = NotifierProvider.autoDispose
    .family<CloudAccountSearch, CloudSearchState, CloudAccountSearchKey>(
      CloudAccountSearch.new,
    );
