import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../extension/state/extension_providers.dart';
import '../../../foundation/text/text_fold.dart';
import '../../../library/state/cloud/cloud_account_states_impl.dart'
    show CloudAccountView;
import '../../../library/ui/covers/source_mark.dart';
import '../../../plugins/state/plugin_actions_provider.dart';
import '../../domain/results/search_place.dart';
import '../../domain/source/source_list.dart';
import '../../domain/source/source_prefs.dart';
import '../../domain/source/source_site.dart';
import '../../state/results/search_cloud_accounts.dart';
import '../../state/results/search_place_setting.dart';
import '../../state/results/search_scope.dart';
import '../../state/source/playing_sources_provider.dart';
import '../../state/source/source_group_provider.dart';
import '../cloud/cloud_kinds.dart';

const _markSize = 40.0;

enum _Tab { music, cloud, group }

/// Opens "where to search" from the right; the picked place, or null when
/// closed. The caller stores it. With Pro the sheet also lists the cloud
/// accounts, marks the pinned places and filters them by name, an account by
/// its kind too.
Future<SearchPlace?> showSearchPlaceSheet(BuildContext context) =>
    showKSideSheet<SearchPlace>(
      context,
      rowArrows: true,
      focusSheet: true,
      builder: (_) => const _Places(),
    );

/// [items] with the pinned ones on top, as in the Plugin sheet; both parts keep
/// their order.
List<T> _pinnedFirst<T>(List<T> items, bool Function(T) pinned) => [
  ...items.where(pinned),
  ...items.whereNot(pinned),
];

class _Places extends ConsumerStatefulWidget {
  const _Places();

  @override
  ConsumerState<_Places> createState() => _PlacesState();
}

class _PlacesState extends ConsumerState<_Places> {
  final _query = TextEditingController();

  /// Which button is chosen; null until the user picks one.
  _Tab? _tab;

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final chosen = ref.watch(activeSearchPlaceProvider);
    final sources = ref.watch(playingSourcesProvider).value ?? const [];
    final clouds = ref.watch(searchCloudAccountsProvider) ?? const [];
    final pro = ref.watch(pluginStreamingUnlockedProvider);
    final pins = ref.watch(searchPinsProvider);
    final registry = ref.watch(extensionRegistryProvider);
    final folded = foldDiacritics(_query.text.trim());
    bool matches(String name) =>
        folded.isEmpty || foldDiacritics(name).contains(folded);
    Widget row(
      SearchPlace place,
      Widget mark,
      String name,
      String line, {
      bool pinned = false,
    }) {
      final title = Text(name, maxLines: 2, overflow: TextOverflow.ellipsis);
      return SelectionRow(
        key: ValueKey(place),
        selected: chosen == place,
        leading: mark,
        // To look at only: pins are set in the Plugin sheet.
        title: pinned
            ? Row(
                spacing: KSpace.x2,
                children: [
                  Expanded(child: title),
                  Icon(
                    KIcons.pinFilled,
                    size: KIconSize.sm,
                    color: scheme.onSurfaceVariant,
                    semanticLabel: l10n.searchPlacePinned,
                  ),
                ],
              )
            : title,
        subtitle: Text(line),
        onTap: () => Navigator.of(context).pop(place),
      );
    }

    Widget tile(IconData icon) => ExcludeSemantics(
      child: Container(
        width: _markSize,
        height: _markSize,
        decoration: BoxDecoration(
          color: scheme.secondaryContainer,
          borderRadius: BorderRadius.circular(_markSize / 4),
        ),
        child: Icon(icon, color: scheme.onSecondaryContainer),
      ),
    );
    Widget heading(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(
        KSpace.x4,
        KSpace.x4,
        KSpace.x4,
        KSpace.x1,
      ),
      child: Semantics(
        header: true,
        child: Text(
          text,
          style: theme.textTheme.titleSmall?.copyWith(
            color: scheme.onSurfaceVariant,
          ),
        ),
      ),
    );
    final group = ref.watch(sourceGroupProvider);
    Widget sourceRow(SourceRowData source) => row(
      PluginPlace(source.installId),
      SourceMark.plugin(source.installId, source.name, size: _markSize),
      source.name,
      // Where what is typed goes.
      group?.installs[source.installId] ??
          switch (source.webPage) {
            final page? => siteOf(page),
            null => l10n.onlineSourcesChipMusic,
          },
      pinned: pins.contains(source.installId),
    );
    String kindName(CloudAccountView account) =>
        cloudKindOf(registry, account.kind)?.shortTitle(context) ?? '';
    Widget accountRow(CloudAccountView account) => row(
      CloudPlace(account.uid),
      SourceMark.cloud(account.uid, size: _markSize),
      account.name,
      kindName(account),
      pinned: pins.contains(cloudPinId(account.kind)),
    );
    final music = _pinnedFirst([
      for (final s in sources)
        if (!pro || matches(s.name)) s,
    ], (s) => pins.contains(s.installId));
    final accounts = _pinnedFirst([
      for (final a in clouds)
        if (matches(a.name) || matches(kindName(a))) a,
    ], (a) => pins.contains(cloudPinId(a.kind)));
    final filtering = pro && folded.isNotEmpty;
    bool grouped(String installId) =>
        group?.installs.containsKey(installId) ?? false;
    final hasGroup = sources.any((s) => grouped(s.installId));
    // The buttons only once there is an account or a group to show.
    final hasCloud = pro && clouds.isNotEmpty;
    final kinds = hasCloud || hasGroup;
    final picked = switch (_tab) {
      _Tab.cloud when !hasCloud => null,
      _Tab.group when !hasGroup => null,
      final tab => tab,
    };
    // Else the button that holds the chosen place, else the first with a row.
    final tab =
        picked ??
        switch (chosen) {
          CloudPlace() when hasCloud => _Tab.cloud,
          PluginPlace(:final installId) when grouped(installId) => _Tab.group,
          _ when sources.any((s) => !grouped(s.installId)) => _Tab.music,
          _ when hasCloud => _Tab.cloud,
          _ when hasGroup => _Tab.group,
          _ => _Tab.music,
        };
    final listed = [
      if (filtering)
        ...music.map(sourceRow)
      else if (tab != _Tab.cloud)
        ...music
            .where((s) => grouped(s.installId) == (tab == _Tab.group))
            .map(sourceRow),
      if (pro && (filtering || tab == _Tab.cloud)) ...accounts.map(accountRow),
    ];

    final sheetHeader = Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(
        KSpace.x6,
        KSpace.x2,
        KSpace.x2,
        KSpace.x2,
      ),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(
                l10n.searchPlaceTitle,
                style: pickerTitleStyle(theme.textTheme),
              ),
            ),
          ),
          KIconButton(
            icon: KIcons.close,
            tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
            onPressed: () => Navigator.of(context).pop(),
          ),
        ],
      ),
    );
    Widget kind(String label, _Tab value) => KChip(
      label: Text(label),
      selected: tab == value,
      onTap: () => setState(() => _tab = value),
    );
    final list = SingleChildScrollView(
      padding: const EdgeInsets.only(bottom: KSpace.x4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (sources.isNotEmpty || clouds.isNotEmpty)
            row(
              const AllPlaces(),
              tile(KIcons.online),
              l10n.searchAll,
              clouds.isEmpty
                  ? l10n.searchEverywhereLine(sources.length)
                  : sources.isEmpty
                  ? l10n.searchEverywhereCloudLine
                  : l10n.searchEverywhereAllKinds,
            ),
          row(
            const LibraryPlace(),
            tile(KIcons.library),
            l10n.navLibrary,
            l10n.searchPlaceLibraryLine,
          ),
          if (filtering)
            heading(l10n.searchPlaceResults)
          else if (kinds)
            Semantics(
              container: true,
              label: l10n.searchPlaceKinds,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  KSpace.x4,
                  KSpace.x3,
                  KSpace.x4,
                  KSpace.x2,
                ),
                child: Wrap(
                  spacing: KSpace.x2,
                  runSpacing: KSpace.x2,
                  children: [
                    kind(l10n.onlineSourcesChipMusic, _Tab.music),
                    if (hasCloud) kind(l10n.onlineSourcesChipCloud, _Tab.cloud),
                    if (hasGroup) kind(group!.label(context), _Tab.group),
                  ],
                ),
              ),
            )
          else if (sources.isNotEmpty)
            heading(l10n.onlineSourcesChipMusic),
          ...listed,
          if (filtering && listed.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: KSpace.x4,
                vertical: KSpace.x6,
              ),
              child: Text(
                l10n.onlineSourcesNoMatch(_query.text.trim()),
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
        ],
      ),
    );
    if (!pro) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          sheetHeader,
          Expanded(child: list),
        ],
      );
    }
    // Its own scaffold, so the keyboard takes its room from the list and the
    // field stays above it.
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: KEscForward(
        from: context,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: KStripOverList(
                strip: sheetHeader,
                // Its own group: rows scrolled out of view lie below the
                // field's place and would otherwise follow it in Tab order.
                list: FocusTraversalGroup(child: list),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                KSpace.x4,
                KSpace.x2,
                KSpace.x4,
                KSpace.x4,
              ),
              child: KFilterField(
                controller: _query,
                hint: l10n.searchPlaceFilterHint,
                persistent: true,
                autofocus: false,
                onClose: () {},
                onChanged: (_) => setState(() {}),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
