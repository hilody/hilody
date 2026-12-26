import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody_ui/hilody_ui.dart';

import '../plugins/repos/repositories_page.dart';
import 'preview/skin_preview_page.dart';
import 'preview/skin_preview_target.dart';
import 'store/skin_store_page.dart';

/// `skins` sub-tree of the Settings branch (store, repositories, preview).
GoRoute buildSkinsRoute() => GoRoute(
  path: 'skins',
  pageBuilder: (_, state) =>
      _page(state, SkinStorePage(part: state.uri.queryParameters['kind'])),
  routes: [
    GoRoute(
      path: 'repositories',
      pageBuilder: (_, state) =>
          _page(state, const RepositoriesPage(from: RepositoriesFrom.skins)),
    ),
    GoRoute(
      path: 'preview',
      pageBuilder: (_, state) {
        final extra = state.extra;
        final id = state.uri.queryParameters['id'];
        final SkinPreviewTarget target;
        if (extra is SkinPreviewTarget) {
          target = extra;
        } else if (id != null && id.isNotEmpty) {
          target = InstalledSkinPreviewTarget(
            id,
            part: state.uri.queryParameters['kind'],
          );
        } else {
          return _page(state, const SkinStorePage());
        }
        return _page(
          state,
          SkinPreviewPage(key: ValueKey(target), target: target),
        );
      },
    ),
  ],
);

Page<void> _page(GoRouterState state, Widget child) =>
    KDetailPage(key: state.pageKey, child: child);
