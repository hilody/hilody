import 'dart:async';

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:hilody/src/extension/state/extension_providers.dart';
import 'package:hilody/src/extension/state/extension_registry.dart';
import 'package:hilody/src/library/state/cloud/browse/cloud_browse_lookup.dart';
import 'package:hilody/src/library/state/cloud/cloud_account_states_impl.dart'
    show CloudAccountView;
import 'package:hilody/src/library/state/cloud/cloud_accounts_providers.dart';
import 'package:hilody/src/platform/state/network_cost_provider.dart';
import 'package:hilody_source_api/hilody_source_api.dart';

import 'browse_lookup.dart';
import 'cloud_kinds.dart';

CloudAccountView cloudAccount(String uid, [String kind = 'subsonic']) => (
  uid: uid,
  kind: kind,
  name: uid,
  account: 'user',
  root: 'https://example.test',
  addedAt: 1,
  lastScanAt: null,
);

/// A library answer of songs (and one album and artist) of [uid].
Result<CloudLibrarySearchResult, SourceError> libraryAnswer(
  String uid,
  List<String> songs, {
  String? next,
}) => Ok(
  CloudLibrarySearchResult(
    songs: BrowsePage(
      items: [
        for (final id in songs)
          CloudSongItem(accountUid: uid, locator: id, relPath: id),
      ],
      nextPageToken: next,
    ),
    albums: BrowsePage(
      items: [CloudAlbumCard(accountUid: uid, id: 'al', title: 'Album')],
    ),
    artists: BrowsePage(
      items: [CloudArtistCard(accountUid: uid, id: 'ar', name: 'Artist')],
    ),
  ),
);

class OnlineNetwork implements NetworkCost {
  @override
  NetworkCostLevel get current => NetworkCostLevel.unmetered;

  @override
  Stream<NetworkCostLevel> get changes => const Stream.empty();

  @override
  Future<void> dispose() async {}
}

/// What a container needs to search cloud accounts, less the database.
List<Override> cloudSearchOverrides({
  required Stream<List<CloudAccountView>> Function() accounts,
  required FutureOr<Object?> Function(String uid) adapter,
  Set<String>? needsLogin,
  List<String>? reportedAuthFailed,
  ExtensionRegistry? registry,
}) {
  final login = needsLogin ?? <String>{};
  return [
    extensionRegistryProvider.overrideWithValue(registry ?? testCloudRegistry),
    cloudAccountsProvider.overrideWith((ref) => accounts()),
    networkCostProvider.overrideWithValue(OnlineNetwork()),
    cloudBrowseLookupProvider.overrideWithValue(
      browseLookup((uid, _) async => adapter(uid)),
    ),
    cloudBrowseAuthProvider.overrideWithValue((
      isNeedsLogin: login.contains,
      reportAuthFailed: (uid) {
        reportedAuthFailed?.add(uid);
        login.add(uid);
      },
    )),
    cloudBrowseTouchProvider.overrideWithValue((uid) async {}),
    liveLibraryFolderKeysProvider.overrideWithValue((uid) async => const {}),
  ];
}
