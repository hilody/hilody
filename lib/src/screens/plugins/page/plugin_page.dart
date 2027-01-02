import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/ui/leave_page.dart';
import '../../../plugins/domain/plugin_page_location.dart';
import '../../../plugins/state/alerts_provider.dart';
import '../../../plugins/state/install_ops.dart';
import '../../../plugins/state/plugin_page_provider.dart';
import '../../../plugins/state/plugin_run_provider.dart'
    show pluginPauseProvider;
import '../../../plugins/state/plugin_store_providers.dart';
import '../../settings/ui/settings_scaffold.dart';
import '../plugin_paths.dart';
import '../plugin_slots.dart';
import '../remove/remove_flow.dart';
import '../config/config_form.dart';
import 'abilities_block.dart';
import 'config_slot.dart';
import 'data_block.dart';
import 'details_block.dart';
import 'error_band.dart';
import 'plugin_head_card.dart';
import 'plugin_page_header.dart';
import 'soon_blocks.dart';
import 'update_band.dart';

/// The page of one installed plugin ("Chi tiết plugin"): head card, the update
/// and error bands, an extension's block, Chi tiết, "Plugin này làm được", the
/// slot of the plugin's settings, Kết nối and Dữ liệu. The header's 🗑 removes the plugin. While the
/// list is read the page is blank; an unreadable list and a plugin that is gone
/// each say so.
class PluginPage extends ConsumerStatefulWidget {
  const PluginPage({super.key, required this.installId});

  final String installId;

  @override
  ConsumerState<PluginPage> createState() => _PluginPageState();
}

class _PluginPageState extends ConsumerState<PluginPage> {
  /// The user confirmed the removal: the page is blank until it leaves, so the
  /// plugin vanishing from the list never shows "không còn được cài".
  bool _removing = false;

  /// The plugin's name while the page is blank for a removal, so the header
  /// keeps it instead of falling back to "Chi tiết plugin".
  String? _lastName;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final page = ref.watch(pluginPageProvider(widget.installId));
    final data = _removing ? null : page.value;
    if (data != null) _lastName = data.row.name;
    return KDetailTitleHost(child: _scaffold(context, l10n, page, data));
  }

  Widget _scaffold(
    BuildContext context,
    AppLocalizations l10n,
    AsyncValue<PluginPageData?> page,
    PluginPageData? data,
  ) {
    return SettingsScaffold(
      title: l10n.pluginsPageTitle,
      parentPath: PluginPaths.store,
      // Every child stays built for two reasons: a link can scroll to the
      // settings form (`?section=config`), and the header title follows the
      // name in the head card, which a lazy list would drop while scrolled.
      buildAll: true,
      revealable: true,
      // While the plugin is read the page has no children to scroll to.
      revealReady: page.hasValue,
      headerBuilder: (context, onBack) => PluginPageHeader(
        name: data?.row.name,
        pinnedName: _removing ? _lastName : null,
        onBack: onBack,
        actions: [
          if (data != null)
            KIconButton(
              icon: KIcons.delete,
              emphasis: KIconEmphasis.critical,
              tooltip: l10n.pluginsRemoveTooltip(data.row.name),
              onPressed: () => unawaited(_remove()),
            ),
        ],
      ),
      children: _children(context, l10n, page, data),
    );
  }

  List<Widget> _children(
    BuildContext context,
    AppLocalizations l10n,
    AsyncValue<PluginPageData?> page,
    PluginPageData? data,
  ) {
    if (_removing) return const [];
    if (page.hasError) {
      return [
        KEmpty(
          announce: true,
          icon: KIcons.warning,
          message: l10n.pluginsPageLoadFailed,
          action: KErrorAction(label: l10n.pluginsRetry, onPressed: _retry),
        ),
      ];
    }
    if (page.isLoading) return const [];
    if (data == null) {
      return [
        KEmpty(
          announce: true,
          icon: KIcons.extension,
          message: l10n.pluginsPageGone,
          action: KErrorAction(
            label: l10n.pluginsPageToStore,
            onPressed: () => context.go(PluginPaths.store),
          ),
        ),
      ];
    }
    final hasConfig = data.manifest?.config.isNotEmpty ?? false;
    final pausedUntil = ref.watch(pluginPauseProvider(widget.installId));
    final slot = readSlot(
      'plugin page slot',
      () => ref.watch(pluginPageSlotProvider(widget.installId)),
    );
    return [
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: KSpace.x3,
        children: [
          PluginHeadCard(data: data),
          if (data.update != null) UpdateBand(data: data),
          // One red band: a problem of the plugin first, the 429 pause last.
          if (PluginErrorBand.applies(data))
            // Under the scaffold's scope: [Mở cấu hình] reveals the form
            // without leaving the page.
            Builder(
              builder: (bandContext) => PluginErrorBand(
                data: data,
                onOpenConfig: () => unawaited(
                  KRevealScope.of(bandContext).reveal(pluginPageConfigSection),
                ),
              ),
            )
          else if (pausedUntil != null)
            PluginPausedBand(installId: widget.installId, until: pausedUntil),
        ],
      ),
      ?slot,
      // Chi tiết, the abilities and the settings share one child; the spacing
      // is the scaffold's block gap, so every section is apart by the same amount.
      // Keyed: the form keeps what is being typed when the slot above comes or
      // goes.
      Column(
        key: const ValueKey('plugin-page-settings'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: SettingsScaffold.blockGap,
        children: [
          DetailsBlock(data: data),
          if (data.manifest case final manifest?)
            AbilitiesBlock(manifest: manifest),
          if (hasConfig)
            ConfigSlot(
              child: ConfigForm(
                installId: widget.installId,
                locked: _formLocked(data),
              ),
            ),
        ],
      ),
      const ConnectionBlock(),
      DataBlock(
        installId: widget.installId,
        kind: data.kind,
        webPage: data.manifest?.webPage,
        viewOnly: data.viewOnly,
      ),
    ];
  }

  /// The form is dimmed only while the package is broken or this plugin is
  /// being updated in place. `reinstallFromFile` is a broken package too (a
  /// file-installed plugin whose package folder is missing), so it locks.
  bool _formLocked(PluginPageData data) =>
      data.updating ||
      data.alerts.contains(PluginAlert.packageMissing) ||
      data.alerts.contains(PluginAlert.broken) ||
      data.alerts.contains(PluginAlert.reinstallFromFile);

  void _retry() {
    ref.invalidate(installedPluginsProvider);
    ref.invalidate(pluginPageProvider(widget.installId));
  }

  Future<void> _remove() async {
    final gone = await removePluginFlow(
      context,
      ref.read(installOpsProvider),
      widget.installId,
      onBeforeRemove: () {
        if (mounted) setState(() => _removing = true);
      },
    );
    if (!mounted) return;
    if (!gone) {
      setState(() => _removing = false);
      return;
    }
    leavePageWhenShown(context, fallback: PluginPaths.store);
  }
}
