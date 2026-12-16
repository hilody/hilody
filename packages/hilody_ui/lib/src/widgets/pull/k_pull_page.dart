import 'package:flutter/widgets.dart';

import 'k_pull_page_route.dart';

/// A pull-down route in a declarative navigator.
class KPullPage<T> extends Page<T> {
  const KPullPage({super.key, super.name, required this.child});

  final Widget child;

  @override
  Route<T> createRoute(BuildContext context) => _KPullPageRoute<T>(this);
}

class _KPullPageRoute<T> extends KPullPageRoute<T> {
  _KPullPageRoute(KPullPage<T> page) : super(settings: page);

  // A new page with the same key replaces settings on the existing route.
  @override
  Widget buildContent(BuildContext context) => (settings as KPullPage<T>).child;
}
