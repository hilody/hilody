import 'package:go_router/go_router.dart';
import 'package:hilody_ui/hilody_ui.dart';

import 'ui/local_search_view.dart';
import 'ui/search_page.dart';

/// Path of the search screen under the Search root.
const searchFindPath = '/search/find';

/// The Search tab: its root, and the search screen mobile pushes over it.
/// `?q=` searches at once; with `&fill=1` it only fills the field.
GoRoute searchRoute() => GoRoute(
  path: '/search',
  builder: (_, _) => const SearchPage(),
  routes: [
    GoRoute(
      path: 'find',
      pageBuilder: (context, state) => KDetailPage(
        key: state.pageKey,
        child: LocalSearchView(
          initialQuery: state.uri.queryParameters['q'] ?? '',
          fillOnly: state.uri.queryParameters['fill'] == '1',
          pushed: true,
        ),
      ),
    ),
  ],
);
