import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart' show BorderRadius, BuildContext;

import '../../../../l10n/gen/app_localizations.dart';
import '../browse/item_covers.dart';
import 'menu_action_runner.dart';
import 'menu_header.dart';
import 'menu_model.dart';

/// Turns a [MenuSpec] into the pages `showKLayeredMenu` shows: one renderer
/// for every kind of item and both shells. Rows run through [runner] once the
/// menu has closed.
///
/// [onHeaderTap] makes the header a button (the `›` of a song menu, Alt+Enter
/// too) that runs it and keeps the menu open. [favorite] makes the heart row
/// a live toggle that follows it and keeps the menu open when pressed.
KMenuPage renderMenu(
  MenuSpec spec,
  AppLocalizations l10n,
  MenuActionRunner runner, {
  void Function(bool viaKeyboard)? onHeaderTap,
  ValueListenable<bool>? favorite,
  bool showHeader = true,
}) {
  final pages = <String, KMenuPage>{};
  KMenuPage? pageOf(String? key) {
    if (key == null) return null;
    return pages.putIfAbsent(key, () {
      if (key == advancedPageKey) {
        return _page(
          MenuPageSpec(title: l10n.libraryMenuAdvanced, groups: spec.advanced),
          pageOf,
          l10n,
          runner,
        );
      }
      final page = spec.pages[key];
      if (page == null) throw StateError('menu has no page "$key"');
      return _page(page, pageOf, l10n, runner);
    });
  }

  final header = spec.header;
  var overRunning = false;
  final bar = spec.actionBar;
  final rows = {for (final item in spec.tileRows) item.id: item};
  final slots = bar == null
      ? const <MenuItemId, KMenuAction>{}
      : _actionBar(
          bar,
          l10n,
          runner,
          favorite: favorite,
          favoriteClosesWhenOn:
              spec.favoriteClosesWhenOn || bar.favoriteIds.length > 1,
          favoriteClosesWhenOff: spec.favoriteClosesWhenOff,
        );
  return KMenuPage(
    header: !showHeader
        ? null
        : MenuHeaderView(
            header: header,
            onAction: header.action == null
                ? null
                : () => runner.run(header.action!.action),
            onActionOver: switch (header.action?.action) {
              // One dialog at a time: a second tap while it is open does nothing.
              final RunOverAction over => (menu) async {
                if (overRunning) return false;
                overRunning = true;
                try {
                  return await runner.runOver(over, menu: menu);
                } finally {
                  overRunning = false;
                }
              },
              _ => null,
            },
          ),
    onHeaderTap: onHeaderTap,
    headerHint: onHeaderTap == null ? null : l10n.libraryMenuSongInfo,
    groups: _groups(
      spec.groups,
      pageOf,
      l10n,
      runner,
      favorite: favorite,
      favoriteClosesWhenOn: spec.favoriteClosesWhenOn,
      favoriteClosesWhenOff: spec.favoriteClosesWhenOff,
    ),
    headerAction: slots[MenuItemId.favorite],
    actions: [
      for (final id in spec.tiles ?? const <MenuItemId>[])
        if (rows[id] case final item?)
          _tile(item, pageOf, l10n, runner)
        else
          ?slots[id],
      if (spec.advanced.any((group) => group.isNotEmpty))
        KMenuAction(
          icon: KIcons.advanced,
          label: l10n.libraryMenuAdvanced,
          tooltip: l10n.libraryMenuAdvanced,
          opens: KMenuRow(
            title: l10n.libraryMenuAdvanced,
            icon: KIcons.advanced,
            opens: pageOf(advancedPageKey),
          ),
        ),
    ],
  );
}

KMenuAction _tile(
  MenuItemSpec item,
  KMenuPage? Function(String?) pageOf,
  AppLocalizations l10n,
  MenuActionRunner runner,
) {
  final row = _row(item, pageOf, l10n, runner);
  return KMenuAction(
    icon: item.icon,
    label: switch (item.id) {
      MenuItemId.play || MenuItemId.playThis => l10n.libraryPlay,
      MenuItemId.playNext => l10n.libraryMenuBarNext,
      MenuItemId.queueAppend => l10n.libraryMenuBarQueueEnd,
      MenuItemId.playlist => l10n.libraryMenuBarPlaylist,
      MenuItemId.shuffle => l10n.libraryMenuBarShuffle,
      MenuItemId.sleepTimer => l10n.libraryMenuBarSleepTimer,
      MenuItemId.lyrics => l10n.libraryMenuBarLyrics,
      _ => item.title,
    },
    tooltip: item.title,
    liveTooltip: item.liveTitle,
    liveLabel: item.liveTileLabel,
    active: item.tileActive,
    disabledReason: item.active
        ? null
        : item.subtitle ?? l10n.libraryRowCannotPlay,
    opens: row.opens == null ? null : row,
    onPressed: row.onTap,
    onRunOver: row.onRunOver,
  );
}

Map<MenuItemId, KMenuAction> _actionBar(
  MenuActionBarSpec bar,
  AppLocalizations l10n,
  MenuActionRunner runner, {
  ValueListenable<bool>? favorite,
  bool favoriteClosesWhenOn = false,
  bool favoriteClosesWhenOff = false,
}) {
  final isSong = bar.kind == MenuBarKind.song;
  final liveFav = bar.favoriteDisabledReason != null
      ? null
      : (bar.favoriteLive ?? favorite);

  KMenuAction favoriteSlot() {
    final tooltip = isSong
        ? l10n.libraryFavoriteAdd
        : l10n.libraryMenuFavoriteAll;
    final onTooltip = isSong
        ? l10n.libraryFavoriteRemove
        : l10n.libraryMenuBarUnfavoriteAll;
    if (bar.favoriteDisabledReason != null) {
      return KMenuAction(
        icon: KIcons.heart,
        label: tooltip,
        tooltip: tooltip,
        disabledReason: bar.favoriteDisabledReason,
        onPressed: () {},
      );
    }
    if (liveFav != null) {
      void toggle(BuildContext? menu) {
        final current = liveFav.value;
        final action =
            bar.favoriteToggle?.call(current) ??
            (bar.favoriteIds.isNotEmpty
                ? MenuAction.favorite(bar.favoriteIds, on: !current)
                : bar.favoriteAction);
        if (action != null) runner.run(action, menu: menu);
      }

      final closesOnTap = (favoriteClosesWhenOn || favoriteClosesWhenOff)
          ? () => liveFav.value ? favoriteClosesWhenOn : favoriteClosesWhenOff
          : null;
      return KMenuAction(
        icon: KIcons.heart,
        onIcon: KIcons.heartFilled,
        label: tooltip,
        tooltip: tooltip,
        onTooltip: onTooltip,
        on: liveFav,
        closesOnTap: closesOnTap,
        onPressed: () => toggle(null),
        onStay: toggle,
      );
    }
    final on = bar.favoriteOn;
    return KMenuAction(
      icon: on ? KIcons.heartFilled : KIcons.heart,
      label: on ? onTooltip : tooltip,
      tooltip: on ? onTooltip : tooltip,
      onPressed: () {
        final action =
            bar.favoriteToggle?.call(on) ??
            bar.favoriteAction ??
            (bar.favoriteIds.isNotEmpty
                ? MenuAction.favorite(bar.favoriteIds, on: !on)
                : null);
        if (action != null) runner.run(action);
      },
    );
  }

  return {
    MenuItemId.playNext: KMenuAction(
      icon: KIcons.playlistPlay,
      label: l10n.libraryMenuBarNext,
      tooltip: l10n.libraryMenuPlayNext,
      disabledReason: bar.playNextDisabledReason,
      onPressed: bar.playNext ?? () => runner.playNext(bar.queueIds),
    ),
    MenuItemId.queueAppend: KMenuAction(
      icon: KIcons.queueMusic,
      label: l10n.libraryMenuBarQueueEnd,
      tooltip: l10n.libraryMenuAddToQueueEnd,
      disabledReason: bar.enqueueDisabledReason,
      onPressed: bar.enqueue ?? () => runner.enqueue(bar.queueIds),
    ),
    MenuItemId.favorite: favoriteSlot(),
    MenuItemId.playlist: KMenuAction(
      icon: KIcons.playlistAdd,
      label: l10n.libraryMenuBarPlaylist,
      tooltip: l10n.libraryMenuAddToPlaylist,
      onRunOver: switch (bar.playlistAction) {
        final AddToPlaylistAction add => () => runner.runAddToPlaylistOver(
          add.request,
        ),
        final RunOverAction over => () => runner.runOver(over),
        _ => null,
      },
      onPressed: switch (bar.playlistAction) {
        AddToPlaylistAction() || RunOverAction() => null,
        null => bar.playlistLoad == null ? () {} : null,
        final action => () => runner.run(action),
      },
      onLoad: switch (bar.playlistLoad) {
        null => null,
        final load => () async {
          final step = await load();
          return step == null
              ? null
              : () => runner.runOver(RunOverAction(step));
        },
      },
      busyLabel: l10n.onlineMenuBarLoading,
      loadFailedLabel: l10n.playlistAddFailed,
    ),
  };
}

KMenuPage _page(
  MenuPageSpec page,
  KMenuPage? Function(String? key) pageOf,
  AppLocalizations l10n,
  MenuActionRunner runner,
) => KMenuPage(
  title: page.title,
  note: page.note,
  groups: _groups(page.groups, pageOf, l10n, runner),
  groupTitles: page.groupTitles,
);

List<List<KMenuRow>> _groups(
  List<List<MenuItemSpec>> groups,
  KMenuPage? Function(String? key) pageOf,
  AppLocalizations l10n,
  MenuActionRunner runner, {
  ValueListenable<bool>? favorite,
  bool favoriteClosesWhenOn = false,
  bool favoriteClosesWhenOff = false,
}) => [
  for (final group in groups)
    [
      for (final item in group)
        _row(
          item,
          pageOf,
          l10n,
          runner,
          favorite: favorite,
          favoriteClosesWhenOn: favoriteClosesWhenOn,
          favoriteClosesWhenOff: favoriteClosesWhenOff,
        ),
    ],
];

KMenuRow _row(
  MenuItemSpec item,
  KMenuPage? Function(String? key) pageOf,
  AppLocalizations l10n,
  MenuActionRunner runner, {
  ValueListenable<bool>? favorite,
  bool favoriteClosesWhenOn = false,
  bool favoriteClosesWhenOff = false,
}) {
  final action = item.action;
  if (favorite != null &&
      item.id == MenuItemId.favorite &&
      action is FavoriteAction) {
    final closesOnTap = (favoriteClosesWhenOn || favoriteClosesWhenOff)
        ? () => favorite.value ? favoriteClosesWhenOn : favoriteClosesWhenOff
        : null;
    return KMenuRow(
      key: item.key,
      title: l10n.libraryFavoriteAdd,
      onTitle: l10n.libraryFavoriteRemove,
      icon: KIcons.heart,
      onIcon: KIcons.heartFilled,
      on: favorite,
      closesOnTap: closesOnTap,
      onTap: () =>
          runner.run(MenuAction.favorite(action.ids, on: !favorite.value)),
    );
  }
  final trailing = item.trailing;
  final cover = item.cover;
  return KMenuRow(
    key: item.key,
    title: item.title,
    subtitle: item.subtitle,
    icon: item.icon,
    leading: cover == null
        ? null
        : AlbumCover(
            itemKey: cover.itemKey,
            coverKey: cover.coverKey,
            dimension: 40,
            radius: BorderRadius.circular(8),
          ),
    onTap:
        action == null ||
            action is RunOverAction ||
            action is AddToPlaylistAction
        ? null
        : () => runner.run(action),
    onRunOver: switch (action) {
      RunOverAction() => () => runner.runOver(action),
      AddToPlaylistAction(:final request) => () => runner.runAddToPlaylistOver(
        request,
      ),
      _ => null,
    },
    opens: pageOf(item.page),
    chips: [
      for (final chip in item.chips)
        KMenuChip(label: chip.label, onTap: () => runner.run(chip.action)),
    ],
    chipsExpanded: item.chipsOpen,
    trailing: trailing == null
        ? null
        : KMenuTrailing(
            icon: trailing.icon,
            tooltip: trailing.tooltip,
            enabled: trailing.enabled,
            onPressed: () => runner.run(trailing.action),
          ),
    trailingActions: [
      for (final t in item.trailingActions)
        KMenuTrailing(
          icon: t.icon,
          tooltip: t.tooltip,
          enabled: t.enabled,
          onPressed: () => runner.run(t.action),
        ),
    ],
    enabled: item.enabled,
    soonLabel: item.soon ? l10n.appComingSoon : null,
    danger: item.danger,
    proLabel: item.pro ? l10n.proBadge : null,
    shortcutLabel: item.shortcut,
    hint: item.hint,
    liveTitle: item.liveTitle,
    liveSubtitle: item.liveSubtitle,
  );
}
