import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../database/tables.dart' show PluginRow;
import '../../../plugins/state/plugin_store_providers.dart';
import '../../domain/contract/source_scripts.dart';
import '../detail/detail_key.dart';
import '../online_browse_providers.dart';

/// Watches the install a page belongs to while a paged save runs. It is
/// current only while the plugin row is the one the page was made from and
/// the plugin is not locked; [onLost] fires once when that stops being true.
class SaveInstallGuard {
  SaveInstallGuard(
    ProviderContainer container,
    this.key, {
    required this._onLost,
  }) {
    final id = key.browse.installId;
    _row = container.listen(installedPluginProvider(id), (_, _) => _check());
    _scripts = container.listen(
      onlineSourceScriptsProvider(id),
      (_, _) => _check(),
    );
  }

  final DetailKey key;
  final void Function() _onLost;
  late final ProviderSubscription<AsyncValue<PluginRow?>> _row;
  late final ProviderSubscription<SourceScripts> _scripts;
  bool _lost = false;

  /// Whether the install is still the one the save started on.
  bool get current {
    if (_lost) return false;
    final row = _row.read().value;
    if (row == null ||
        row.installedAt != key.browse.installedAt ||
        row.packageSha256 != key.browse.packageSha256) {
      return false;
    }
    return switch (_scripts.read()) {
      SourceLocked() || SourceNotInstalled() || SourceUnreadable() => false,
      _ => true,
    };
  }

  void _check() {
    if (_lost || current) return;
    _lost = true;
    _onLost();
  }

  void dispose() {
    _row.close();
    _scripts.close();
  }
}
