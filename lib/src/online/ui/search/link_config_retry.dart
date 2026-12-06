import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../plugins/state/plugin_store_providers.dart';
import '../../domain/failure/online_failure.dart';
import '../../state/link/link_open_controller.dart';
import '../../state/link/link_open_state.dart';

/// The link page's twin of `ConfigRetry`: when the source's settings may
/// have fixed a failed `resolve` it asks again, on the same edges (last
/// required field filled: at once; a value changed with nothing missing:
/// once after [debounce]). Only a failure a setting can fix is retried.
class LinkConfigRetry extends ConsumerStatefulWidget {
  const LinkConfigRetry({
    super.key,
    required this.linkKey,
    required this.child,
    this.debounce = const Duration(seconds: 1),
  });

  final LinkKey linkKey;
  final Widget child;
  final Duration debounce;

  @override
  ConsumerState<LinkConfigRetry> createState() => _LinkConfigRetryState();
}

class _LinkConfigRetryState extends ConsumerState<LinkConfigRetry> {
  static const _configKinds = {
    OnlineFailureKind.needsConfig,
    OnlineFailureKind.authRequired,
    OnlineFailureKind.authFailed,
  };

  Timer? _timer;

  /// The last settings actually read; loading and error values in between
  /// do not erase it.
  PluginConfigStatus? _last;

  @override
  void initState() {
    super.initState();
    _last = ref
        .read(pluginConfigStatusProvider(widget.linkKey.installId))
        .value;
  }

  void _retry() {
    final state = ref.read(linkOpenProvider(widget.linkKey));
    if (state is LinkFailed && _configKinds.contains(state.failure.kind)) {
      ref.read(linkOpenProvider(widget.linkKey).notifier).retry();
    }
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
      _retry();
    } else if (now.missingRequired.isEmpty && !identical(was.data, now.data)) {
      _timer?.cancel();
      _timer = Timer(widget.debounce, () {
        if (mounted) _retry();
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
    ref.listen(pluginConfigStatusProvider(widget.linkKey.installId), _onStatus);
    return widget.child;
  }
}
