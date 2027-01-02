import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../extension/state/extension_providers.dart';
import '../../../foundation/text/text_fold.dart';
import '../../../plugins/domain/install/free_rule.dart';
import '../../../plugins/state/plugin_actions_provider.dart';
import '../../domain/source/source_list.dart';
import '../../state/source/cloud_kind_setting.dart';
import '../../state/source/online_sources_provider.dart';
import '../../state/source/source_group_provider.dart';
import '../states/online_clock.dart';
import 'cloud_rows.dart';
import 'sheet_actions.dart';
import 'sheet_result.dart';
import 'source_row.dart';
import 'sources_sheet_empty.dart';
import 'sources_sheet_header.dart';

export 'sheet_result.dart';

/// Opens the sources ("Plugin") side sheet and completes when it is gone.
/// The opener refocuses its button only on [SourcesSheetResult.closed]: after
/// [SourcesSheetResult.navigated] the user is on another page.
Future<SourcesSheetResult> showOnlineSourcesSheet(BuildContext context) async {
  final result = await showKSideSheet<SourcesSheetResult>(
    context,
    rowArrows: true,
    focusSheet: true,
    builder: (_) => _SheetFrame(opener: context),
  );
  return result ?? SourcesSheetResult.closed;
}

/// Its own messenger and a transparent scaffold, so a toast is drawn inside
/// the sheet, above the scrim, not on the page below.
class _SheetFrame extends StatelessWidget {
  const _SheetFrame({required this.opener});

  /// The page that opened the sheet: what outlives it opens from there.
  final BuildContext opener;

  @override
  Widget build(BuildContext context) => ScaffoldMessenger(
    child: Scaffold(
      backgroundColor: Colors.transparent,
      body: KEscForward(
        from: context,
        child: _SheetBody(opener: opener),
      ),
    ),
  );
}

enum _Chip { music, cloud, group }

class _SheetBody extends ConsumerStatefulWidget {
  const _SheetBody({required this.opener});

  final BuildContext opener;

  @override
  ConsumerState<_SheetBody> createState() => _SheetBodyState();
}

class _SheetBodyState extends ConsumerState<_SheetBody> {
  // Both reset on each open: the sheet is built fresh.
  // Null until the user taps a chip: the chip then follows the source in use,
  // also when the group arrives after the first frame.
  late _Chip? _chip = ref.read(activeCloudSourceProvider) != null
      ? _Chip.cloud
      : null;
  final _query = TextEditingController();
  late final SheetActions _actions = SheetActions(
    context,
    ref,
    opener: widget.opener,
  );

  /// The filter field appears from this many sources on.
  static const _filterFrom = 6;

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final view = ref.watch(onlineSourcesProvider).value;
    final rows = view?.rows ?? const <SourceRowData>[];
    final group = ref.watch(sourceGroupProvider);
    bool grouped(SourceRowData r) =>
        group?.installs.containsKey(r.installId) ?? false;
    final hasGroup = rows.any(grouped);
    final chip = switch (_chip) {
      // Its last source was removed, or the group is being read again.
      _Chip.group when !hasGroup => _Chip.music,
      null =>
        rows.any((r) => r.isCurrent && grouped(r)) ? _Chip.group : _Chip.music,
      final picked => picked,
    };
    final chipRows = [
      for (final r in rows)
        if (grouped(r) == (chip == _Chip.group)) r,
    ];
    final count = chip == _Chip.cloud
        ? cloudRowCount(ref.read(extensionRegistryProvider))
        : (view == null ? null : chipRows.length);
    final empty = view != null && chipRows.isEmpty;
    final filter = rows.length >= _filterFrom || _query.text.isNotEmpty;
    // The keyboard is already off this height (the scaffold resizes), and the
    // system bar too (the side sheet's safe area).
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: KStripOverList(
            strip: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SourcesSheetHeader(
                  count: count,
                  onStore: _actions.openStore,
                  onClose: _actions.close,
                ),
                _chips(l10n, chip, hasGroup ? group!.label(context) : null),
              ],
            ),
            // Its own group: rows scrolled out of view lie below the field's
            // place and would otherwise come after it in the Tab order.
            list: FocusTraversalGroup(
              child: empty && chip != _Chip.cloud
                  ? SourcesSheetEmpty(onAdd: _actions.openStore)
                  : SingleChildScrollView(
                      padding: const EdgeInsets.only(bottom: KSpace.x4),
                      child: _list(l10n, view, chip, chipRows),
                    ),
            ),
          ),
        ),
        if (filter)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              KSpace.x4,
              KSpace.x2,
              KSpace.x4,
              KSpace.x4,
            ),
            child: KFilterField(
              controller: _query,
              hint: l10n.onlineSourcesFilterHint,
              persistent: true,
              autofocus: false,
              onClose: () {},
              onChanged: (_) => setState(() {}),
            ),
          ),
      ],
    );
  }

  Widget _chips(AppLocalizations l10n, _Chip chip, String? groupLabel) =>
      Semantics(
        container: true,
        label: l10n.onlineSourcesChips,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            KSpace.x4,
            0,
            KSpace.x4,
            KSpace.x2,
          ),
          child: Wrap(
            spacing: KSpace.x2,
            runSpacing: KSpace.x2,
            children: [
              KChip(
                label: Text(l10n.onlineSourcesChipMusic),
                selected: chip == _Chip.music,
                onTap: () => setState(() => _chip = _Chip.music),
              ),
              KChip(
                label: Text(l10n.onlineSourcesChipCloud),
                selected: chip == _Chip.cloud,
                onTap: () => setState(() => _chip = _Chip.cloud),
              ),
              if (groupLabel != null)
                KChip(
                  label: Text(groupLabel),
                  selected: chip == _Chip.group,
                  onTap: () => setState(() => _chip = _Chip.group),
                ),
            ],
          ),
        ),
      );

  Widget _list(
    AppLocalizations l10n,
    OnlineSourcesView? view,
    _Chip chip,
    List<SourceRowData> chipRows,
  ) {
    final q = _query.text.trim();
    final folded = foldDiacritics(q);
    if (chip == _Chip.cloud) {
      return CloudRows(
        folded: folded,
        empty: _none(l10n.onlineSourcesCloudNoMatch(q)),
        onPickKind: _actions.pickCloud,
        onOpen: _actions.openCloudPage,
        onPin: _actions.togglePin,
      );
    }
    if (view == null) return const SizedBox.shrink();
    final cloudActive = ref.watch(activeCloudSourceProvider) != null;
    final now = ref.watch(onlineClockProvider)();
    final shown = [
      for (final r in chipRows)
        if (folded.isEmpty || foldDiacritics(r.name).contains(folded)) r,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (shown.isEmpty) _none(l10n.onlineSourcesNoMatch(q)),
        for (final r in shown)
          SourceRow(
            key: ValueKey(r.installId),
            row: cloudActive && r.isCurrent
                ? SourceRowData(
                    installId: r.installId,
                    name: r.name,
                    capabilities: r.capabilities,
                    locked: r.locked,
                    pinned: r.pinned,
                    usedAt: r.usedAt,
                    isCurrent: false,
                    broken: r.broken,
                    playsMusic: r.playsMusic,
                    webPage: r.webPage,
                  )
                : r,
            unlocked: view.unlocked,
            now: now,
            onPick: () => _actions.pick(r.installId),
            onSettings: () => _actions.openPluginPage(r.installId),
            onPin: () => _actions.togglePin(r.installId),
            onWeb: (url) => _actions.openWeb(r.installId, url),
          ),
        if (shown.isNotEmpty && !ref.watch(pluginStreamingUnlockedProvider))
          _freeLine(l10n, viewOnly: view.rows.any((r) => !r.playsMusic)),
      ],
    );
  }

  Widget _none(String text) => Padding(
    padding: const EdgeInsets.symmetric(
      horizontal: KSpace.x4,
      vertical: KSpace.x6,
    ),
    child: Text(
      text,
      textAlign: TextAlign.center,
      style: Theme.of(context).textTheme.bodyMedium
          ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
    ),
  );

  Widget _freeLine(AppLocalizations l10n, {required bool viewOnly}) => Padding(
    padding: const EdgeInsets.fromLTRB(KSpace.x4, KSpace.x3, KSpace.x4, 0),
    child: Text(
      viewOnly
          ? l10n.onlineSourcesFreeLineViewOnly(freeStreamingLimit)
          : l10n.onlineSourcesFreeLine(freeStreamingLimit),
      style: Theme.of(context).textTheme.bodySmall
          ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
    ),
  );
}
