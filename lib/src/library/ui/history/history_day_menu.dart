import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../media/domain/track_art.dart';
import '../../../media/domain/track_playable.dart';
import '../../domain/history/history_days.dart';
import '../../domain/history/history_models.dart';
import '../../domain/history/history_ranges.dart';
import '../../state/history/history_providers.dart';
import '../../state/history/most_played_selection.dart';
import '../browse/library_navigation.dart';
import '../browse/library_labels.dart';
import '../menus/menu_items.dart';
import '../menus/menu_layout.dart';
import '../menus/menu_model.dart';
import '../menus/open_menu.dart';
import 'history_delete_day.dart';
import 'history_labels.dart';
import 'history_locations.dart';
import 'history_toasts.dart';

/// Opens the ⋮ menu of one day (also opened by long press or right click on
/// the day's bar): play the day, shuffle it, add it to a playlist, remove it.
/// [today] names the day in the menu's head.
Future<void> openHistoryDayMenu(
  BuildContext context,
  HistoryDay day,
  DateTime today, {
  bool viaKeyboard = false,
}) => openMenu(context, (container, env) async {
  return buildHistoryDayMenu(
    env.l10n,
    day,
    today,
    clearing: container.read(historyClearingProvider),
  );
}, viaKeyboard: viaKeyboard);

/// The day menu; "Open in Most played" shows that one day there.
MenuSpec buildHistoryDayMenu(
  AppLocalizations l10n,
  HistoryDay day,
  DateTime today, {
  required bool clearing,
}) {
  final ids = PlayableQueue(day.plays.map((p) => p.track)).ids;
  final full = historyFullDate(l10n, day.start);
  final label = historyDayLabel(l10n, day.start, today);
  final reason = ids.isNotEmpty ? null : l10n.libraryNothingToPlay;
  final spec = MenuSpec(
    header: MenuHeader(
      image: MenuImage.tile,
      tileIcon: KIcons.dateAdded,
      art: TrackArt.local(coverKey: null, seed: full),
      title: label,
      // The title can be only a weekday: the date says which one.
      subtitle: [
        historyDate(day.start.millisecondsSinceEpoch),
        l10n.historyDayPlays(day.playCount),
      ].join(' · '),
      note: [
        l10n.librarySongCount(day.songCount),
        formatTotalDuration(l10n, day.listenedMs),
      ].join(' · '),
    ),
    groups: [
      [
        MenuItemSpec(
          MenuItemId.play,
          icon: KIcons.play,
          title: l10n.historyMenuPlayDay,
          enabled: ids.isNotEmpty,
          subtitle: reason,
          action: MenuAction.run(
            (ctx) =>
                playHistoryOrToast(ctx, (a) => a.playDay(day, label: full)),
          ),
        ),
        MenuItemSpec(
          MenuItemId.shuffle,
          icon: KIcons.shuffle,
          title: l10n.libraryShuffle,
          enabled: ids.isNotEmpty,
          subtitle: reason,
          action: MenuAction.run(
            (ctx) => playHistoryOrToast(
              ctx,
              (a) => a.playDay(day, shuffle: true, label: full),
            ),
          ),
        ),
        addToPlaylistRow(l10n, ids, full, disabledReason: reason),
        MenuItemSpec(
          // The id of the "go to" rows: no dedicated id exists for this one.
          MenuItemId.link,
          icon: KIcons.mostPlayed,
          title: l10n.historyMostPlayedOpenDay,
          action: MenuAction.run((ctx) => openHistoryDayInMostPlayed(ctx, day)),
        ),
      ],
      [
        MenuItemSpec(
          MenuItemId.historyClear,
          icon: KIcons.delete,
          title: l10n.historyMenuDeleteDay,
          enabled: !clearing,
          danger: true,
          action: MenuAction.run((ctx) => deleteHistoryDay(ctx, day)),
        ),
      ],
    ],
  );
  return placeMenu(spec, MenuKind.listPage);
}

/// Sets Most played to the one day [day] and opens the page. A push, so Back
/// returns to the History page.
Future<void> openHistoryDayInMostPlayed(
  BuildContext context,
  HistoryDay day,
) async {
  final start = localDay(day.start);
  ProviderScope.containerOf(context, listen: false)
      .read(mostPlayedRangeProvider.notifier)
      .set(const MostPlayedRange().withCustom(start, start));
  unawaited(openLibraryPage<void>(context, HistoryLocations.mostPlayed));
}
