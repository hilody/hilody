import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:kanaru_ui/kanaru_ui.dart';

import '../../../library/ui/menus/more_button.dart';
import '../../domain/contract/online_card.dart';
import '../../state/search/online_play.dart';
import '../../state/see_all/see_all_ref.dart';
import '../menus/online_menu_present.dart';

/// The artist whose page lists [listKey]'s rows, so the song menu on it never
/// links back to that page; null on any other list.
String? ownArtistOf(OnlineListKey listKey) => switch (listKey) {
  DetailListKey(:final detail) when detail.kind == OnlineCardKind.artist =>
    detail.id,
  SeeAllListKey(ref: DetailSeeAll(kind: OnlineCardKind.artist, :final id)) =>
    id,
  PagedListKey(:final ownArtist?) => ownArtist,
  _ => null,
};

/// Opens the menu of the online song [card] listed on [listKey].
void openSongMenuOf(
  BuildContext context,
  OnlineCard card,
  OnlineListKey listKey, {
  bool viaKeyboard = false,
}) => unawaited(
  openOnlineSongMenu(
    context,
    card: card,
    installId: listKey.installId,
    ownArtistId: ownArtistOf(listKey),
    viaKeyboard: viaKeyboard,
  ),
);

/// The ⋮ of an online song row.
Widget onlineSongMoreButton(
  BuildContext context,
  OnlineCard card,
  OnlineListKey listKey,
) => LibraryMoreButton(
  onPressed: ({required viaKeyboard}) =>
      openSongMenuOf(context, card, listKey, viaKeyboard: viaKeyboard),
);

/// Long press, right click and the menu key of an online song row open its
/// menu.
Widget onlineSongMenuRegion(
  BuildContext context,
  OnlineCard card,
  OnlineListKey listKey, {
  required Widget child,
}) => KContextRegion(
  onOpen: (at) =>
      openSongMenuOf(context, card, listKey, viaKeyboard: at == null),
  child: child,
);
