import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/ui/browse/library_list_scaffold.dart';
import '../../../plugins/state/plugin_store_providers.dart';
import '../../domain/contract/online_card.dart';
import '../../domain/contract/online_page.dart';
import '../../state/search/online_list_key.dart';
import '../../state/search/online_play.dart' show OnlinePlayPage;
import '../search/play_feedback.dart';
import 'online_card_lines.dart' show onlineCardFooterExtent;
import 'online_card_tile.dart';

/// The tracks of a shelf in order, a repeated id counted once: the queue a
/// tap on one of its track cards plays (the page's own queue holds no shelf).
List<OnlineCard> shelfTracks(PageSection section) {
  final seen = <String>{};
  return [
    for (final c in section.cards)
      if (c.kind == OnlineCardKind.track && seen.add(c.id)) c,
  ];
}

/// The sliver of a `shelf` section: a sideways row of [OnlineCardTile]s. A
/// track card plays the shelf's tracks from it on [listKey]. [onSeeAll] adds
/// the `›` of the title (null: a plain title); [onlyLabel] names it when it
/// selects a chip. [page] is the album, playlist
/// or artist page the shelf is on (null: none, the queue is the plugin's).
/// [context] is the page's: a play asks it, not the card that may have
/// scrolled off, whether the page is still there.
List<Widget> shelfSlivers(
  BuildContext context,
  PageSection section, {
  required OnlineListKey listKey,
  required OnlinePlayPage? page,
  VoidCallback? onSeeAll,
  String? onlyLabel,
}) {
  final l10n = AppLocalizations.of(context);
  final width = KLayout.shelfCard(
    FormFactor.of(context),
    MediaQuery.textScalerOf(context),
  );
  final scaler = MediaQuery.textScalerOf(context);
  final queue = shelfTracks(section);
  final footer = onlineCardFooterExtent(scaler, section.cards);
  return [
    SliverPadding(
      padding: const EdgeInsets.only(bottom: KSpace.x3),
      sliver: SliverToBoxAdapter(
        child: KShelf(
          title: section.title ?? '',
          itemCount: section.cards.length,
          itemWidth: width,
          height: width + footer,
          padding: EdgeInsets.symmetric(horizontal: libraryGutter(context)),
          onSeeAll: onSeeAll,
          seeAllTooltip: onlyLabel ?? l10n.libraryShelfSeeAll,
          seeAllLabel: onlyLabel ?? l10n.onlineSeeAllOf(section.title ?? ''),
          itemBuilder: (_, i) => Consumer(
            builder: (context, ref, _) => OnlineCardTile(
              card: section.cards[i],
              listKey: listKey,
              cellFooterExtent: footer,
              onPlay: (card) =>
                  _playShelf(context, ref, listKey, page, queue, card),
            ),
          ),
        ),
      ),
    ),
  ];
}

void _playShelf(
  BuildContext context,
  WidgetRef ref,
  OnlineListKey listKey,
  OnlinePlayPage? page,
  List<OnlineCard> queue,
  OnlineCard card,
) {
  final index = queue.indexWhere((c) => c.id == card.id);
  final name = ref.read(installedPluginProvider(listKey.installId)).value?.name;
  if (index < 0 || name == null) {
    showAppSnackBar(context, AppLocalizations.of(context).libraryPlayFailed);
    return;
  }
  unawaited(
    playOnlineCard(
      context,
      ref,
      installId: listKey.installId,
      listKey: listKey,
      sourceName: name,
      queue: queue,
      index: index,
      page: page,
      mounted: () => context.mounted,
    ),
  );
}
