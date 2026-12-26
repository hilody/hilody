import 'package:flutter_riverpod/flutter_riverpod.dart' show ProviderContainer;

import '../../../library/ui/menus/menu_loaders.dart' show ItemGoneException;
import '../../../plugins/state/plugin_store_providers.dart';

/// The name of the source [installId] for a menu header. Throws
/// [ItemGoneException] when the plugin is no longer installed.
String onlineSourceName(ProviderContainer container, String installId) {
  final row = container.read(installedPluginProvider(installId)).value;
  if (row == null) throw ItemGoneException('plugin $installId');
  return row.name;
}
