import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../plugins/state/plugin_store_providers.dart';

/// Watches the source's settings for one page and says what they mean:
///
/// - a required field is empty: [onMissing] with the field titles (no run);
/// - the last required field was filled (or the first read says all is
///   filled): [onReady] at once;
/// - a change of the settings while nothing required is missing: [onChanged]
///   once, after [debounce] without a further change (a login failure may be
///   fixed by a new key).
///
/// While the settings load or the plugin is gone, nothing is known and
/// nothing happens; a read that fails before any read worked is
/// [onUnreadable]. The page ignores each call outside the states
/// it can fix. The timer is cancelled by [dispose].
class PageConfig {
  PageConfig({
    required this.onMissing,
    required this.onReady,
    required this.onChanged,
    required this.onUnreadable,
    this.debounce = const Duration(seconds: 1),
  });

  final void Function(List<String> fieldTitles) onMissing;
  final void Function() onReady;
  final void Function() onChanged;

  /// The settings could not be read and were never read before.
  final void Function() onUnreadable;
  final Duration debounce;

  Timer? _timer;

  /// The last settings actually read: loading and error values in between do
  /// not erase it, so "missing, loading, ready" is still an edge.
  PluginConfigStatus? _last;
  bool _disposed = false;

  void update(AsyncValue<PluginConfigStatus?> status) {
    final now = status.value;
    if (_disposed) return;
    if (now == null) {
      if (status.hasError && _last == null) onUnreadable();
      return;
    }
    final was = _last;
    _last = now;
    if (now.missingRequired.isNotEmpty) {
      _timer?.cancel();
      onMissing([for (final f in now.missingRequired) f.title]);
    } else if (was == null || was.missingRequired.isNotEmpty) {
      _timer?.cancel();
      onReady();
    } else if (!identical(was.data, now.data)) {
      _timer?.cancel();
      _timer = Timer(debounce, () {
        if (!_disposed) onChanged();
      });
    }
  }

  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _timer = null;
  }
}
