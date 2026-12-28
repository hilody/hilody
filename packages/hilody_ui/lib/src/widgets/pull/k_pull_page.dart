import 'package:flutter/widgets.dart';

import 'k_pull_page_route.dart';

/// A pull-down route in a declarative navigator.
class KPullPage<T> extends Page<T> {
  const KPullPage({super.key, super.name, this.growsFrom, required this.child});

  final Widget child;

  /// See [KPullPageRoute.growsFrom]; only the value of the pushed page counts.
  final KGrowsFrom? growsFrom;

  @override
  Route<T> createRoute(BuildContext context) => _KPullPageRoute<T>(this);
}

class _KPullPageRoute<T> extends KPullPageRoute<T> {
  _KPullPageRoute(KPullPage<T> page)
    : super(settings: page, growsFrom: page.growsFrom);

  // A new page with the same key replaces settings on the existing route.
  @override
  Widget buildContent(BuildContext context) => (settings as KPullPage<T>).child;
}
