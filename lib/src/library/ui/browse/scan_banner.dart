import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../platform/domain/media_permissions.dart';
import '../../../platform/state/media_permissions_provider.dart';
import '../../domain/scan_status.dart';
import '../../state/music_folders_providers.dart';
import '../../state/scan_providers.dart';

final _log = Logger('library.ui');

/// Thin line under the sub-tabs while a scan runs: what it is doing and, once
/// known, how far it is. Nothing is drawn otherwise. The progress bar is
/// determinate only, so it never animates on its own.
class ScanBanner extends ConsumerWidget {
  const ScanBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(scanStatusProvider).value;
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    if (status is ScanFailed && status.kind == 'permission') {
      final hasLocalFolders =
          ref.watch(musicFoldersProvider).value?.isNotEmpty ?? false;
      if (!hasLocalFolders) return const SizedBox.shrink();
      return _PermissionBanner(l10n: l10n);
    }
    if (status is! ScanRunning) return const SizedBox.shrink();
    final known = status.total > 0;
    final text = switch (status.phase) {
      ScanPhase.listing => l10n.libraryScanning,
      ScanPhase.tags =>
        known
            ? l10n.libraryScanningTags(status.done, status.total)
            : l10n.libraryScanningTagsCount(status.done),
      ScanPhase.covers =>
        known
            ? l10n.libraryScanningCovers(status.done, status.total)
            : l10n.libraryScanningCoversStart,
    };
    final showBar = known && status.phase != ScanPhase.listing;
    return Semantics(
      liveRegion: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: KSpace.x1),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              text,
              style: Theme.of(context).textTheme.labelMedium
                  ?.copyWith(color: scheme.onSurfaceVariant),
            ),
            if (showBar) ...[
              const KGap(KSpace.x1),
              KProgressBar(
                value: (status.done / status.total).clamp(0.0, 1.0),
                thickness: 3,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Music permission is missing (Android): a thin error line above the list,
/// which keeps showing the songs already known. The button asks for the
/// permission, or opens the system settings once Android stops asking.
class _PermissionBanner extends ConsumerStatefulWidget {
  const _PermissionBanner({required this.l10n});

  final AppLocalizations l10n;

  @override
  ConsumerState<_PermissionBanner> createState() => _PermissionBannerState();
}

class _PermissionBannerState extends ConsumerState<_PermissionBanner> {
  late final AppLifecycleListener _lifecycle;
  bool _busy = false;
  bool _rescanned = false;
  bool _blocked = false;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _recheck);
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _ask() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final notifier = ref.read(mediaPermissionStateProvider.notifier);
      if (_blocked) {
        // The answer comes back through [_recheck].
        await notifier.openSettings();
      } else {
        _rescanWhenGranted(await notifier.request());
      }
    } on Object catch (e) {
      // The type only: the message may name paths or the device.
      _log.warning('permission request failed: ${e.runtimeType}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _recheck() async {
    if (!mounted || _busy) return;
    _rescanWhenGranted(
      await ref.read(mediaPermissionStateProvider.notifier).refresh(),
    );
  }

  /// The strip is drawn from the last scan, so only a new one takes it away.
  void _rescanWhenGranted(MediaPermissionState? now) {
    if (!mounted || _rescanned || now == null || now.audioBlocked) return;
    _rescanned = true;
    unawaited(ref.read(libraryScanCommandsProvider).rescan());
  }

  @override
  Widget build(BuildContext context) {
    final l10n = widget.l10n;
    _blocked =
        ref.watch(mediaPermissionStateProvider).value?.audio ==
        MediaPermissionStatus.permanentlyDenied;
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: KSpace.x1),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: scheme.errorContainer,
          borderRadius: KRadius.sm,
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: KSpace.x3,
            vertical: KSpace.x1,
          ),
          child: Row(
            children: [
              Icon(
                KIcons.permissionMissing,
                size: KIconSize.xs,
                color: scheme.onErrorContainer,
              ),
              const KGap(KSpace.x2),
              Expanded(
                child: Text(
                  l10n.libraryPermissionMissing,
                  style: Theme.of(context).textTheme.labelMedium
                      ?.copyWith(color: scheme.onErrorContainer),
                ),
              ),
              TextButton(
                onPressed: _busy ? null : _ask,
                child: Text(
                  _blocked
                      ? l10n.homePermissionOpenSettings
                      : l10n.libraryGrantPermission,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
