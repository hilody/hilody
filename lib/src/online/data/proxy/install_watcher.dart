import 'dart:async';

import 'package:logging/logging.dart';

import '../../../database/tables.dart' show PluginRow;
import '../../../plugins/data/store/plugin_rows.dart';
import '../../../plugins/domain/package/plugin_kind.dart';
import 'install_view.dart';

final _log = Logger('online.proxy');

/// The installs of [_kinds] (streaming by default), kept in memory from
/// `PluginRows.watchLive()`, and the drop watcher: [onDrop] runs once for every
/// install that is gone or whose `installed_at` changed (removed, or removed
/// and installed again).
///
/// An update keeps `installed_at`: it refreshes the view
/// and drops nothing. While the stream is in error the last snapshot stays.
/// It holds no lock state.
class InstallWatcher implements InstallLookup {
  InstallWatcher(
    this._rows, {
    required this._onDrop,
    this._kinds = const {PluginKind.streaming},
  }) {
    _subscription = _rows.watchLive().listen(
      _onRows,
      onError: (Object e) =>
          _log.warning('The plugin rows stream failed (${e.runtimeType})'),
    );
  }

  final PluginRows _rows;
  final void Function(String installId) _onDrop;
  final Set<PluginKind> _kinds;
  late final StreamSubscription<List<PluginRow>> _subscription;
  final _ready = Completer<void>();
  final _names = <String, String>{};
  var _views = <String, InstallView>{};
  var _isReady = false;

  @override
  bool get isReady => _isReady;

  @override
  Future<void> get ready => _ready.future;

  @override
  InstallView? view(String installId) => _views[installId];

  /// Every live install of the last snapshot.
  Iterable<InstallView> get views => _views.values;

  @override
  String? nameOf(String installId) => _names[installId];

  void _onRows(List<PluginRow> rows) {
    final next = <String, InstallView>{};
    for (final row in rows) {
      final view = viewOf(row, _rows.manifestOf(row), kinds: _kinds);
      if (view != null) next[view.installId] = view;
    }
    final dropped = [
      for (final old in _views.values)
        if (next[old.installId]?.installedAt != old.installedAt) old.installId,
    ];
    _views = next;
    // Callbacks read the old name; the new ones are kept afterwards.
    for (final id in dropped) {
      try {
        _onDrop(id);
      } on Object catch (e) {
        _log.warning('A drop handler failed (${e.runtimeType})');
      }
    }
    for (final view in next.values) {
      _names[view.installId] = view.name;
    }
    _isReady = true;
    if (!_ready.isCompleted) _ready.complete();
  }

  Future<void> close() async {
    await _subscription.cancel();
    if (!_ready.isCompleted) _ready.complete();
  }
}
