import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../data/skins/skin_files.dart';
import '../../data/store/plugin_store_rules.dart' show isPackageDirShape;
import '../../domain/skins/skin_install_id.dart';
import '../../domain/skins/skin_store_models.dart';
import 'skin_store_providers.dart';
import 'skin_views_provider.dart';

final _log = Logger('skin_source');

/// Bounded, symlink-refusing file reader bound to one installed skin folder.
typedef SkinFileBytesReader = Future<Uint8List?> Function(String name);

/// The installed skins of [views] that have the part [part], each with the
/// folder its files may be read from (null when it cannot be drawn) and why.
/// Refuses install ids and folder names of the wrong shape, so no other module
/// needs to import `plugins/data/`.
Iterable<
  ({InstalledSkinView view, String? dir, SkinUnreadableReason? unreadable})
>
installedSkinsWithPart(
  Iterable<InstalledSkinView> views,
  String part, {
  bool Function(InstalledSkinView view)? also,
}) sync* {
  for (final view in views) {
    if (!isSkinInstallIdShape(view.installId)) {
      _log.warning('Refused installed skin with invalid install id shape');
      continue;
    }
    if (!view.parts.contains(part) && !(also?.call(view) ?? false)) continue;
    final packageDir = view.packageDir;
    final validDir = packageDir != null && isPackageDirShape(packageDir);
    final drawn = view.manifest?.parts[part] != null;
    final unreadable =
        view.unreadableReason ??
        (drawn && validDir ? null : SkinUnreadableReason.broken);
    yield (
      view: view,
      dir: unreadable == null ? packageDir : null,
      unreadable: unreadable,
    );
  }
}

/// Live skin-store source of the validated skins of one part.
///
/// Retains the last settled list across refreshes (loading states) and stream
/// errors so the drawing places keep showing the last good skin instead of
/// flashing empty or falling back. Only surfaces loading/error when no settled
/// value has ever arrived.
abstract class InstalledSkinsSourceNotifier<R>
    extends Notifier<AsyncValue<List<R>>> {
  List<R>? _last;
  Set<String> _lastUpdateIds = const {};
  Object? _lastLoggedError;
  StackTrace? _lastLoggedStackTrace;

  List<R> records(
    List<InstalledSkinView> views, {
    required Set<String> updateIds,
    required SkinFiles files,
  });

  @override
  AsyncValue<List<R>> build() {
    final installed = ref.watch(installedSkinsProvider);
    final updates = ref.watch(skinUpdatesProvider);
    final files = ref.watch(skinFilesProvider);

    if (updates.hasValue && !updates.hasError) {
      _lastUpdateIds = {for (final u in updates.requireValue) u.row.installId};
    }

    if (installed.hasError) {
      final error = installed.error!;
      final stackTrace = installed.stackTrace!;
      if (!identical(error, _lastLoggedError) ||
          !identical(stackTrace, _lastLoggedStackTrace)) {
        _lastLoggedError = error;
        _lastLoggedStackTrace = stackTrace;
        final last = _last;
        _log.warning(
          last != null
              ? 'Installed skins stream error (keeping last good value): '
                    '${error.runtimeType}'
              : 'Installed skins stream error: ${error.runtimeType}',
          error,
          stackTrace,
        );
      }
      final last = _last;
      if (last != null) return AsyncData(last);
      return AsyncError(error, stackTrace);
    }
    _lastLoggedError = null;
    _lastLoggedStackTrace = null;
    if (!installed.hasValue || installed.isLoading) {
      final last = _last;
      if (last != null) return AsyncData(last);
      if (!installed.hasValue) return const AsyncLoading();
    }

    return AsyncData(
      _last = records(
        installed.requireValue,
        updateIds: _lastUpdateIds,
        files: files,
      ),
    );
  }
}
