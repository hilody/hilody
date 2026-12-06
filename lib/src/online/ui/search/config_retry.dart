import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../plugins/state/plugin_store_providers.dart';
import '../../state/search/online_search_controller.dart';

/// Watches the source's settings for the page below it and asks the search
/// to try again when they may have fixed a failure:
///
/// - the last required field was filled: at once;
/// - a change of the settings while nothing required is missing: once, after
///   [debounce] without a further change (a login failure may be fixed by a
///   new key).
///
/// The search ignores both outside the failures they can fix. While the
/// settings are loading or unreadable nothing is known, so nothing happens.
class ConfigRetry extends ConsumerStatefulWidget {
  const ConfigRetry({
    super.key,
    required this.searchKey,
    this.filter,
    required this.child,
    this.debounce = const Duration(seconds: 1),
  });

  final SearchKey searchKey;

  /// The chip whose search retries; null = the unfiltered one.
  final String? filter;
  final Widget child;
  final Duration debounce;

  @override
  ConsumerState<ConfigRetry> createState() => _ConfigRetryState();
}

class _ConfigRetryState extends ConsumerState<ConfigRetry> {
  Timer? _timer;

  /// The last settings actually read. Loading and error values in between do
  /// not erase it, so "missing, then loading, then ready" is still an edge;
  /// and a covered page, which only hears the last change when it is shown
  /// again, compares it with what it saw before.
  PluginConfigStatus? _last;

  OnlineSearchController get _search =>
      ref.read(searchProviderFor(widget.searchKey, widget.filter).notifier);

  @override
  void initState() {
    super.initState();
    _last = ref
        .read(pluginConfigStatusProvider(widget.searchKey.installId))
        .value;
  }

  void _onStatus(
    AsyncValue<PluginConfigStatus?>? _,
    AsyncValue<PluginConfigStatus?> after,
  ) {
    final now = after.value;
    if (now == null) return;
    final was = _last;
    _last = now;
    if (was == null) return;
    if (was.missingRequired.isNotEmpty && now.missingRequired.isEmpty) {
      _timer?.cancel();
      _search.onConfigReady();
    } else if (now.missingRequired.isEmpty && !identical(was.data, now.data)) {
      // Everything is filled and a value changed (a new key after a refused
      // login): one retry once the writes stop. While a field is still
      // empty a run would fail again.
      _timer?.cancel();
      _timer = Timer(widget.debounce, () {
        if (mounted) _search.onConfigChanged();
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(
      pluginConfigStatusProvider(widget.searchKey.installId),
      _onStatus,
    );
    return widget.child;
  }
}
