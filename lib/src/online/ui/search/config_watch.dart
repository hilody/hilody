import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../plugins/state/plugin_store_providers.dart';
import '../../state/browse/page_config.dart';

/// Watches the source's settings for the page below it and calls [onFixed]
/// when they may have fixed a failure (the edges of [PageConfig]). The first
/// read is not a change and does not call it.
///
/// Another [installId] or [identity] starts over and drops a waiting call;
/// the child keeps its state.
class ConfigWatch extends ConsumerStatefulWidget {
  const ConfigWatch({
    super.key,
    required this.installId,
    required this.identity,
    required this.onFixed,
    required this.child,
  });

  final String installId;

  /// What the page shows (its search or link).
  final Object identity;
  final VoidCallback onFixed;
  final Widget child;

  @override
  ConsumerState<ConfigWatch> createState() => _ConfigWatchState();
}

class _ConfigWatchState extends ConsumerState<ConfigWatch> {
  late PageConfig _config;

  /// The settings were read once: from now on a ready state is news.
  bool _seen = false;

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void didUpdateWidget(ConfigWatch old) {
    super.didUpdateWidget(old);
    if (old.installId == widget.installId && old.identity == widget.identity) {
      return;
    }
    _config.dispose();
    _start();
  }

  void _start() {
    _seen = false;
    _config = PageConfig(
      onMissing: (_) {},
      onReady: _fixed,
      onChanged: _fixed,
      onUnreadable: () {},
    );
    _update(ref.read(pluginConfigStatusProvider(widget.installId)));
  }

  void _update(AsyncValue<PluginConfigStatus?> status) {
    _config.update(status);
    if (status.value != null) _seen = true;
  }

  void _fixed() {
    if (_seen) widget.onFixed();
  }

  @override
  void dispose() {
    _config.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(
      pluginConfigStatusProvider(widget.installId),
      (_, status) => _update(status),
    );
    return widget.child;
  }
}
