import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../tokens/k_motion.dart';
import 'k_folder_picker_source.dart';

/// Loads levels from a [KFolderPickerSource] for one picker: a sync answer
/// shows at once, an async one keeps the previous level while [loading] and
/// raises [showSpinner] only after [KMotion.focusSettle]. A newer [load] turns
/// the older request's `cancelled()` true and its result is dropped.
class KFolderPickerLoader extends ChangeNotifier {
  KFolderPickerLoader(this.source);

  final KFolderPickerSource source;

  /// The level on screen; null until the first one arrives.
  KFolderLevel? level;
  bool loading = false;
  bool failed = false;
  bool showSpinner = false;

  /// Called when a level arrives, before listeners are told.
  void Function(KFolderLevel? previous, KFolderLevel next)? onArrive;

  String? _target;
  int _generation = 0;
  Timer? _spinnerTimer;
  bool _disposed = false;

  /// The id last asked for (what a retry asks again).
  String? get target => _target;

  void load(String? id) {
    final generation = ++_generation;
    _spinnerTimer?.cancel();
    _target = id;
    bool cancelled() => _disposed || generation != _generation;
    final FutureOr<KFolderLevel> result;
    try {
      result = source.level(id, cancelled: cancelled);
    } on Object {
      _fail();
      return;
    }
    if (result is KFolderLevel) {
      _arrive(result);
      return;
    }
    loading = true;
    failed = false;
    showSpinner = false;
    _spinnerTimer = Timer(KMotion.focusSettle, () {
      if (cancelled()) return;
      showSpinner = true;
      notifyListeners();
    });
    result.then(
      (next) {
        if (!cancelled()) _arrive(next);
      },
      onError: (Object _) {
        if (!cancelled()) _fail();
      },
    );
    notifyListeners();
  }

  void _arrive(KFolderLevel next) {
    _spinnerTimer?.cancel();
    final previous = level;
    level = next;
    loading = false;
    failed = false;
    showSpinner = false;
    onArrive?.call(previous, next);
    notifyListeners();
  }

  void _fail() {
    _spinnerTimer?.cancel();
    loading = false;
    failed = true;
    showSpinner = false;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _spinnerTimer?.cancel();
    super.dispose();
  }
}
