import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody_ui/hilody_ui.dart';

import '../../ai/state/store_skill_ops.dart';
import '../plugins/repos/repositories_page.dart';
import 'page/skill_page.dart';
import 'store/skill_store_page.dart';

/// The skill store under `skills`, with its repositories and the page of a
/// skill. It goes before `:id`.
GoRoute buildSkillStoreRoute() => GoRoute(
  path: 'store',
  pageBuilder: (_, state) => _page(state, const SkillStorePage()),
  routes: [
    // Before `:installId`, which would take the word for a skill.
    GoRoute(
      path: 'repositories',
      pageBuilder: (_, state) =>
          _page(state, const RepositoriesPage(from: RepositoriesFrom.skills)),
    ),
    GoRoute(
      path: ':installId',
      pageBuilder: (_, state) => _page(
        state,
        SkillPage(
          installId: state.pathParameters['installId']!,
          review: switch (state.extra) {
            final StoreSkillNeedsReview review => review,
            _ => null,
          },
        ),
      ),
    ),
  ],
);

Page<void> _page(GoRouterState state, Widget child) =>
    KDetailPage(key: state.pageKey, child: child);
