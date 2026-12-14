import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/widgets.dart';

/// React to the player covering the page without dirtying its row builders.
mixin PageTickerListener<T extends StatefulWidget> on State<T> {
  ValueListenable<TickerModeData>? _mode;

  bool get tickersEnabled => _mode!.value.enabled;

  bool get pageOnTop =>
      (ModalRoute.isCurrentOf(context) ?? true) && tickersEnabled;

  void syncPageActivity();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final mode = TickerMode.getValuesNotifier(context);
    if (identical(mode, _mode)) return;
    _mode?.removeListener(syncPageActivity);
    _mode = mode..addListener(syncPageActivity);
  }

  @override
  void dispose() {
    _mode?.removeListener(syncPageActivity);
    super.dispose();
  }
}
