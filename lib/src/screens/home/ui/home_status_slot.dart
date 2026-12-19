import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';

import '../../../library/domain/scan_status.dart';
import '../../../library/state/music_folders_providers.dart';
import '../../../library/state/scan_providers.dart';
import '../../../library/ui/scan/scan_progress_card.dart';
import '../../../platform/domain/media_permissions.dart';
import '../../../platform/state/media_permissions_provider.dart';
import 'home_permission_card.dart';

/// The one card above the shelves: the missing-permission card (Android, not
/// put off this session) or else the scan card (none for a scan that failed
/// for the permission while it is still missing).
///
/// The permission is read again whenever the app comes back to the front (the
/// user may have used the system settings); once it turns from missing to
/// granted the library is scanned again, once.
class HomeStatusSlot extends ConsumerStatefulWidget {
  const HomeStatusSlot({super.key});

  @override
  ConsumerState<HomeStatusSlot> createState() => _HomeStatusSlotState();
}

class _HomeStatusSlotState extends ConsumerState<HomeStatusSlot> {
  late final AppLifecycleListener _lifecycle;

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

  void _recheck() {
    if (!mounted) return;
    unawaited(ref.read(mediaPermissionStateProvider.notifier).refresh());
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(mediaPermissionStateProvider, (before, after) {
      final wasBlocked = before?.value?.audioBlocked ?? false;
      final isBlocked = after.value?.audioBlocked ?? false;
      if (wasBlocked && !isBlocked) {
        unawaited(ref.read(libraryScanCommandsProvider).rescan());
      }
    });
    final permission = ref.watch(mediaPermissionStateProvider).value;
    final audioBlocked = permission != null && permission.audioBlocked;
    final hasLocalFolders =
        audioBlocked &&
        (ref.watch(musicFoldersProvider).value?.isNotEmpty ?? false);
    final later = ref.watch(homePermissionLaterProvider);
    if (hasLocalFolders && !later) {
      return Padding(
        padding: const EdgeInsets.only(bottom: KSpace.x3),
        child: HomePermissionCard(
          blocked: permission.audio == MediaPermissionStatus.permanentlyDenied,
        ),
      );
    }
    // The user put the missing permission off (or never added a local folder):
    // a scan that failed for that very reason is not news, and Try again cannot
    // fix it.
    final status = ref.watch(scanStatusProvider).value;
    if (audioBlocked && status is ScanFailed && status.kind == 'permission') {
      return const SizedBox.shrink();
    }
    return const ScanProgressCard();
  }
}
