import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody_ui/hilody_ui.dart';

import '../plugins/repos/repositories_page.dart';
import 'preview/skin_preview_page.dart';
import 'preview/skin_preview_target.dart';
import 'store/skin_store_page.dart';

/// Hidden `skins` sub-tree of the Settings branch (D10: no live entry points
/// until phase 6 wires them).
GoRoute buildSkinsRoute() => GoRoute(
  path: 'skins',
  pageBuilder: (_, state) => _page(state, const SkinStorePage()),
  routes: [
    GoRoute(
      path: 'repositories',
      pageBuilder: (_, state) =>
          _page(state, const RepositoriesPage(fromSkins: true)),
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
          target = InstalledSkinPreviewTarget(id);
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
