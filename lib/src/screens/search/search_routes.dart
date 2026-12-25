import 'package:go_router/go_router.dart';

import 'ui/local_search_view.dart';

/// The Search tab: the search screen is its root, on both shells.
GoRoute searchRoute() =>
    GoRoute(path: '/search', builder: (_, _) => const LocalSearchView());
