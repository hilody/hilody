import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../plugins/state/plugin_actions_provider.dart';

/// Which edition of Hilody is running, as the screens name it. Public code
/// only shows the Pro surface and holds no Pro logic.
enum AppEdition { free, pro }

/// Follows the license: [AppEdition.pro] while the Pro features this app
/// knows are unlocked.
final appEditionProvider = Provider<AppEdition>(
  (ref) => ref.watch(pluginStreamingUnlockedProvider)
      ? AppEdition.pro
      : AppEdition.free,
);
