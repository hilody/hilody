import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:hilody_ui/hilody_ui.dart';

import '../../../extension/state/extension_registry.dart';
import '../../../library/state/cloud/cloud_account_states_impl.dart';
import 'accounts/account_list_page.dart';
import 'accounts/unsupported_accounts.dart';
import 'cloud_folder_picker_page.dart';
import 'cloud_kinds.dart';
import 'library/detail/cloud_album_page.dart';
import 'library/detail/cloud_artist_page.dart';
import 'library/detail/cloud_playlist_page.dart';

const cloudUnsupportedAccountsPath = '/online/cloud/unsupported';

List<RouteBase> cloudRoutes(ExtensionRegistry registry) {
  // Looked up when a route is matched: a later extension may still add a source.
  CloudKind? find(GoRouterState s) =>
      cloudKindOf(registry, s.pathParameters['kind']!);
  CloudKind kind(GoRouterState s) => find(s)!;
  String? redirect(BuildContext _, GoRouterState s) =>
      find(s) == null ? '/online' : null;
  GoRoute route(
    String suffix,
    Widget Function(BuildContext, GoRouterState) build,
  ) => GoRoute(
    path: 'cloud/:kind/accounts$suffix',
    redirect: redirect,
    pageBuilder: (c, s) => KDetailPage(key: s.pageKey, child: build(c, s)),
  );
  GoRoute detailRoute(String segment, Widget Function(GoRouterState) build) =>
      GoRoute(
        path: 'cloud/:kind/$segment/:uid/:id',
        redirect: redirect,
        pageBuilder: (_, s) => KDetailPage(key: s.pageKey, child: build(s)),
      );
  return [
    GoRoute(
      path: 'cloud/unsupported',
      pageBuilder: (_, s) =>
          KDetailPage(key: s.pageKey, child: const UnsupportedAccountsPage()),
    ),
    route('', (_, s) => CloudAccountListPage(kind: kind(s))),
    route(
      '/add',
      (c, s) => kind(s).entry.accountPage(
        c,
        prefill: s.extra is AccountPrefill ? s.extra as AccountPrefill : null,
      ),
    ),
    route(
      '/:uid/folder',
      (_, s) => CloudFolderPickerPage(
        uid: s.pathParameters['uid']!,
        afterAdd: s.extra == true,
      ),
    ),
    // No redirect: an account without a source can still be removed here.
    GoRoute(
      path: 'cloud/:kind/accounts/:uid',
      pageBuilder: (c, s) {
        final uid = s.pathParameters['uid']!;
        return KDetailPage(
          key: s.pageKey,
          child:
              find(s)?.entry.accountPage(c, uid: uid) ??
              UnsupportedAccountPage(kind: s.pathParameters['kind']!, uid: uid),
        );
      },
    ),
    detailRoute(
      'album',
      (s) => CloudAlbumPage(
        kind: kind(s),
        accountUid: s.pathParameters['uid']!,
        albumId: s.pathParameters['id']!,
        cardHint: s.extra is CloudAlbumCard ? s.extra as CloudAlbumCard : null,
      ),
    ),
    detailRoute(
      'artist',
      (s) => CloudArtistPage(
        kind: kind(s),
        accountUid: s.pathParameters['uid']!,
        artistId: s.pathParameters['id']!,
        cardHint: s.extra is CloudArtistCard
            ? s.extra as CloudArtistCard
            : null,
      ),
    ),
    GoRoute(
      path: 'cloud/:kind/artist/:uid/:id/top-songs',
      redirect: redirect,
      pageBuilder: (_, s) => KDetailPage(
        key: s.pageKey,
        child: CloudArtistTopSongsPage(
          kind: kind(s),
          accountUid: s.pathParameters['uid']!,
          artistId: s.pathParameters['id']!,
          cardHint: s.extra is CloudArtistCard
              ? s.extra as CloudArtistCard
              : null,
        ),
      ),
    ),
    detailRoute(
      'playlist',
      (s) => CloudPlaylistPage(
        kind: kind(s),
        accountUid: s.pathParameters['uid']!,
        playlistId: s.pathParameters['id']!,
        cardHint: s.extra is CloudPlaylistCard
            ? s.extra as CloudPlaylistCard
            : null,
      ),
    ),
  ];
}

String cloudAccountPath(String kind, String uid) =>
    '/online/cloud/$kind/accounts/${Uri.encodeComponent(uid)}';

String cloudAlbumPath(String kind, String uid, String id) =>
    '/online/cloud/$kind/album/${Uri.encodeComponent(uid)}/${Uri.encodeComponent(id)}';

String cloudArtistPath(String kind, String uid, String id) =>
    '/online/cloud/$kind/artist/${Uri.encodeComponent(uid)}/${Uri.encodeComponent(id)}';

String cloudArtistTopSongsPath(String kind, String uid, String id) =>
    '${cloudArtistPath(kind, uid, id)}/top-songs';

String cloudPlaylistPath(String kind, String uid, String id) =>
    '/online/cloud/$kind/playlist/${Uri.encodeComponent(uid)}/${Uri.encodeComponent(id)}';

void openCloudAccountPage(BuildContext context, String kind, String uid) =>
    context.push(cloudAccountPath(kind, uid));

Future<void> openCloudAccountReAdd(
  BuildContext context,
  String sourceUid,
) async {
  final repo = ProviderScope.containerOf(
    context,
    listen: false,
  ).read(cloudAccountRepositoryProvider);
  final prefill = await repo.reAddPrefill(sourceUid);
  if (prefill == null || !context.mounted) return;
  context.push('/online/cloud/${prefill.kind}/accounts/add', extra: prefill);
}
