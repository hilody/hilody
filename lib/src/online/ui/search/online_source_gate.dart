import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../plugins/state/plugin_store_providers.dart';
import '../../state/source/online_sources_provider.dart';
import 'online_locations.dart';

/// Builds [builder] with the display name of the install [installId].
///
/// Loading shows nothing (the first read of the plugin list is not "no
/// plugin"). An install that is gone, or locked by the Free rule, sends the
/// user to the online root once, after the frame. A read error shows nothing source-specific.
class OnlineSourceGate extends ConsumerStatefulWidget {
  const OnlineSourceGate({
    super.key,
    required this.installId,
    required this.builder,
  });

  final String installId;
  final Widget Function(BuildContext context, String sourceName) builder;

  @override
  ConsumerState<OnlineSourceGate> createState() => _OnlineSourceGateState();
}

class _OnlineSourceGateState extends ConsumerState<OnlineSourceGate> {
  bool _left = false;

  @override
  Widget build(BuildContext context) {
    final plugin = ref.watch(installedPluginProvider(widget.installId));
    final row = plugin.value;
    final locked = ref.watch(onlineSourceLockedProvider(widget.installId));
    if (row != null && !locked) return widget.builder(context, row.name);
    if ((locked || plugin.hasValue) && !_left) {
      _left = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) context.go(OnlineLocations.root);
      });
    }
    return const SizedBox.shrink();
  }
}
