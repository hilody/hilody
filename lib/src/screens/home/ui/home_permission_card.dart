import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../platform/state/media_permissions_provider.dart';

final _log = Logger('screens.home');

/// "Later" on the permission card: hides it until the next app start (the
/// provider lives as long as the app's container, never saved).
class HomePermissionLater extends Notifier<bool> {
  @override
  bool build() => false;

  void dismiss() => state = true;
}

final homePermissionLaterProvider = NotifierProvider<HomePermissionLater, bool>(
  HomePermissionLater.new,
);

/// The music permission was taken away (Android): an `errorContainer` card in
/// the status slot of Home with [Later] and [Grant]. When Android no longer
/// asks ([blocked]) the second button opens the app's system settings.
///
/// A refusal needs no message: the card stays (or, once Android stops asking,
/// offers the settings). While a request runs the button is off, so a double
/// tap cannot start two.
class HomePermissionCard extends ConsumerStatefulWidget {
  const HomePermissionCard({super.key, required this.blocked});

  /// The permission is denied for good: only the system settings can fix it.
  final bool blocked;

  @override
  ConsumerState<HomePermissionCard> createState() => _HomePermissionCardState();
}

class _HomePermissionCardState extends ConsumerState<HomePermissionCard> {
  bool _busy = false;

  Future<void> _ask() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final notifier = ref.read(mediaPermissionStateProvider.notifier);
      if (widget.blocked) {
        await notifier.openSettings();
      } else {
        await notifier.request();
      }
    } on Object catch (e) {
      // The type only: the message may name paths or the device.
      _log.warning('permission request failed: ${e.runtimeType}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return ProgressNoticeCard(
      icon: KIcons.permissionMissing,
      tone: ProgressNoticeTone.alert,
      title: Text(l10n.homePermissionTitle),
      subtitle: Text(l10n.homePermissionBody),
      showBar: false,
      actions: [
        TextButton(
          onPressed: ref.read(homePermissionLaterProvider.notifier).dismiss,
          child: Text(l10n.homePermissionLater),
        ),
        FilledButton(
          onPressed: _busy ? null : _ask,
          child: Text(
            widget.blocked
                ? l10n.homePermissionOpenSettings
                : l10n.homePermissionGrant,
          ),
        ),
      ],
    );
  }
}
