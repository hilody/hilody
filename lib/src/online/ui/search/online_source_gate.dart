import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../plugins/state/plugin_store_providers.dart';
import '../../state/source/online_sources_provider.dart';
import 'online_leave.dart';

/// Builds [builder] with the display name of the install [installId].
///
/// Loading shows nothing (the first read of the plugin list is not "no
/// plugin"). An install that is gone, or locked by the Free rule, makes the
/// page leave once ([OnlineLeaveAfterFrame]): back to the page below it, the
/// online root only when nothing is below. A read error shows nothing
/// source-specific.
class OnlineSourceGate extends ConsumerWidget {
  const OnlineSourceGate({
    super.key,
    required this.installId,
    required this.builder,
  });

  final String installId;
  final Widget Function(BuildContext context, String sourceName) builder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final plugin = ref.watch(installedPluginProvider(installId));
    final row = plugin.value;
    final locked = ref.watch(onlineSourceLockedProvider(installId));
    if (row != null && !locked) return builder(context, row.name);
    if (locked || plugin.hasValue) return const OnlineLeaveAfterFrame();
    return const SizedBox.shrink();
  }
}
