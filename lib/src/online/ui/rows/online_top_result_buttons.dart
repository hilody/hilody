import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/ui/menus/menu_loaders.dart' show ItemGoneException;
import '../../../library/ui/menus/more_button.dart';
import '../../domain/contract/online_card.dart';
import '../../state/search/online_play.dart' show OnlineListKey;
import '../match/playable_ids.dart' show isViewOnlySource;
import '../menus/online_add_to_menu.dart';
import '../menus/online_card_fetch.dart';
import '../menus/online_card_menu_present.dart';
import '../menus/online_source_name.dart' show onlineSourceName;
import '../menus/online_page_cancel.dart';
import 'online_favorite_button.dart';
import 'online_row_actions.dart';

/// The right-aligned buttons of the top result card. A marker: the card's
/// focus ring is off while focus is anywhere under it, whatever the type of
/// the button that has it.
class OnlineTopResultButtonGroup extends StatelessWidget {
  const OnlineTopResultButtonGroup({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    spacing: KSpace.x1,
    children: children,
  );
}

/// The buttons of the top result [card], or null when it has none:
///
/// - a track: [Phát] (when [onTrackPlay] is given) · ♥ · the song ⋮;
/// - an album, playlist or artist with a page ([hasPage]): [Phát] · Thêm
///   vào… · the card ⋮;
/// - without a page: only the ⋮ (link copy), and only when [linkCopyable].
Widget? onlineTopResultButtons(
  BuildContext context, {
  required OnlineCard card,
  required OnlineListKey listKey,
  required VoidCallback? onTrackPlay,
  required bool hasPage,
  required bool linkCopyable,
}) {
  final installId = listKey.installId;
  final List<Widget> children;
  if (card.kind == OnlineCardKind.track) {
    children = [
      if (onTrackPlay != null) _PlayButton(onPressed: onTrackPlay),
      OnlineFavoriteButton(installId: installId, card: card),
      onlineSongMoreButton(context, card, listKey),
    ];
  } else if (hasPage) {
    children = [
      _CardPlayButton(key: ValueKey(card.id), card: card, installId: installId),
      // Everything in "Add to…" takes the whole list.
      if (!isViewOnlySource(
        ProviderScope.containerOf(context, listen: false),
        installId,
      ))
        KIconButton(
          tooltip: AppLocalizations.of(context).onlineAddTo,
          icon: KIcons.playlistAdd,
          size: KIconSize.sm,
          padding: const EdgeInsets.all(KSpace.x2),
          onPressed: () => unawaited(
            openOnlineCardAddToMenu(context, card: card, installId: installId),
          ),
        ),
      _cardMore(context, card, installId, hasPage: true),
    ];
  } else if (linkCopyable) {
    children = [_cardMore(context, card, installId, hasPage: false)];
  } else {
    return null;
  }
  return OnlineTopResultButtonGroup(children: children);
}

Widget _cardMore(
  BuildContext context,
  OnlineCard card,
  String installId, {
  required bool hasPage,
}) => LibraryMoreButton(
  onPressed: ({required viaKeyboard}) => unawaited(
    openOnlineCardMenu(
      context,
      card: card,
      installId: installId,
      hasPage: hasPage,
      viaKeyboard: viaKeyboard,
    ),
  ),
);

class _PlayButton extends StatelessWidget {
  const _PlayButton({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => FilledButton.icon(
    onPressed: onPressed,
    icon: Icon(KIcons.play, size: KIconSize.xs),
    label: Text(AppLocalizations.of(context).onlinePlay),
  );
}

/// Phát of an album, playlist or artist card: the card menu's play, in page
/// order. A press while its fetch still runs is ignored (one run); the run is
/// cancelled when the page the card is on is popped.
class _CardPlayButton extends StatefulWidget {
  const _CardPlayButton({
    super.key,
    required this.card,
    required this.installId,
  });

  final OnlineCard card;
  final String installId;

  @override
  State<_CardPlayButton> createState() => _CardPlayButtonState();
}

class _CardPlayButtonState extends State<_CardPlayButton> {
  bool _running = false;

  Future<void> _play() async {
    if (_running) return;
    _running = true;
    final messenger = ScaffoldMessenger.maybeOf(context);
    final failed = AppLocalizations.of(context).libraryPlayFailed;
    try {
      final container = ProviderScope.containerOf(context, listen: false);
      await playDetailCard(
        container,
        context,
        installId: widget.installId,
        sourceName: onlineSourceName(container, widget.installId),
        card: widget.card,
        cancel: cancelOnRoutePop(pageRouteOf(context)),
      );
    } on ItemGoneException {
      // The plugin was removed while the card was on screen.
      if (messenger != null && messenger.mounted) {
        showAppSnackBarOn(messenger, failed);
      }
    } finally {
      _running = false;
    }
  }

  @override
  Widget build(BuildContext context) =>
      _PlayButton(onPressed: () => unawaited(_play()));
}
