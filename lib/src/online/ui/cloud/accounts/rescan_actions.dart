import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../extension/state/extension_providers.dart';
import '../../../../library/state/cloud/cloud_account_states_impl.dart';
import '../../../../library/state/cloud/cloud_settings.dart';
import '../../../../platform/state/network_cost_provider.dart';
import 'sync_action.dart';

class RescanActions extends ConsumerStatefulWidget {
  const RescanActions({
    super.key,
    required this.account,
    required this.status,
    required this.busy,
  });
  final CloudAccountView account;
  final CloudSyncStatus status;
  final bool busy;

  @override
  ConsumerState<RescanActions> createState() => _RescanActionsState();
}

class _RescanActionsState extends ConsumerState<RescanActions> {
  bool _running = false;

  Future<void> _rescan() async {
    // A second tap can arrive before the row is drawn as off.
    if (_running) return;
    setState(() => _running = true);
    final account = widget.account;
    try {
      await runSyncAction(context, account, () => _start(account));
    } finally {
      if (mounted) setState(() => _running = false);
    }
  }

  ({String detail, String notice})? _texts() => ref
      .read(extensionRegistryProvider)
      .cloudSource(widget.account.kind)
      ?.rescanTexts
      ?.call(context);

  Future<void> _start(CloudAccountView account) async {
    final l = AppLocalizations.of(context);
    final ask =
        ref.read(mobileDataDeviceProvider) &&
        ref.read(cloudServicesProvider).metered() &&
        !ref.read(cloudUseMeteredDataProvider);
    var allowMetered = false;
    final notice = _texts()?.notice;
    if (ask) {
      final n = await ref.read(cloudSongCountProvider(account.uid).future);
      if (!mounted) return;
      final choice = await chooseAction(
        context,
        title: l.cloudCell,
        message: [?notice, l.cloudCellDetail(n, account.name)].join('\n\n'),
        cancelLabel: l.cloudWifi,
        confirmLabel: l.cloudScanNow,
      );
      if (!mounted || choice == null) return;
      allowMetered = choice;
    } else if (notice != null) {
      final go = await confirmAction(
        context,
        title: l.cloudRescan,
        message: notice,
        cancelLabel: l.scanSetupSheetCancel,
        confirmLabel: l.cloudScanNow,
      );
      if (!mounted || !go) return;
    }
    await ref
        .read(cloudSyncProvider)
        .fullRescan(account.uid, allowMetered: allowMetered);
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final enabled =
        !widget.busy &&
        !_running &&
        !const {
          SyncPhase.checking,
          SyncPhase.listing,
          SyncPhase.enriching,
        }.contains(widget.status.phase);
    return SetupCard(
      children: [
        SetupRowFrame(
          title: Text(l.cloudRescan),
          subtitle: Text(_texts()?.detail ?? l.cloudRescanDetail),
          leading: const Icon(KIcons.rescan),
          enabled: enabled,
          onTap: enabled ? _rescan : null,
        ),
      ],
    );
  }
}
