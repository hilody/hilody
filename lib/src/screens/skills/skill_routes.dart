import 'package:go_router/go_router.dart';
import 'package:hilody_ui/hilody_ui.dart';

import '../../ai/state/store_skill_ops.dart';
import 'page/skill_page.dart';

/// The repository skill page under `skills`. It goes before `:id`.
GoRoute buildSkillPageRoute() => GoRoute(
  path: 'store/:installId',
  pageBuilder: (_, state) => KDetailPage(
    key: state.pageKey,
    child: SkillPage(
      installId: state.pathParameters['installId']!,
      review: switch (state.extra) {
        final StoreSkillNeedsReview review => review,
        _ => null,
      },
    ),
  ),
);
