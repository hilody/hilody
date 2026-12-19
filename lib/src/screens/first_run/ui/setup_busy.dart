import 'package:flutter/widgets.dart';

/// A section whose actions must not overlap: [whileBusy] marks it busy for
/// the length of one action and clears the mark afterwards, even when the
/// action throws or the section left the tree meanwhile.
mixin SetupBusy<T extends StatefulWidget> on State<T> {
  bool _busy = false;

  bool get busy => _busy;

  Future<void> whileBusy(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
}
