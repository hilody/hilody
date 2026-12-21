import 'package:flutter/widgets.dart';

import 'k_sheet_drag.dart';

/// Protects unsaved choices from being discarded by a mobile sheet drag.
///
/// The guard has no effect outside a [KSheetDrag], which is how desktop sheets
/// retain their existing close behaviour.
class KSheetDiscardGuard extends StatefulWidget {
  const KSheetDiscardGuard({
    super.key,
    required this.needed,
    required this.ask,
    required this.child,
  });

  final bool needed;
  final Future<bool> Function() ask;
  final Widget child;

  @override
  State<KSheetDiscardGuard> createState() => _KSheetDiscardGuardState();
}

class _KSheetDiscardGuardState extends State<KSheetDiscardGuard> {
  VoidCallback? _unregister;
  KSheetDiscardScope? _scope;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scope = KSheetDiscardScope.of(context);
    if (identical(scope, _scope)) return;
    _unregister?.call();
    _scope = scope;
    _unregister = scope?.register(
      needed: () => mounted && widget.needed,
      ask: () => widget.ask(),
    );
  }

  @override
  void dispose() {
    _unregister?.call();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
