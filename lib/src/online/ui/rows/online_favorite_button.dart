import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart' show ScaffoldMessenger;

import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/ui/favorite_heart_button.dart';
import '../../../library/ui/membership/favorite_flows.dart';
import '../../../media/domain/track_id.dart';
import '../../domain/contract/online_card.dart';
import '../../state/actions/online_favorite_locators_provider.dart';
import '../../state/online_data_providers.dart';
import '../match/playable_ids.dart';
import '../menus/online_menu_actions.dart';

final _log = Logger('online.favorite_button');

/// How long a write that succeeded waits for the favourites stream to agree
/// before the button believes the database again.
const _agreeLimit = Duration(seconds: 2);

/// The ♥ of an online song row: filled when the track is in Favorites. A press
/// writes the track's row and flips the favourite; the button shows the value
/// it asked for until the favourites stream agrees (or the write fails and it
/// goes back), and ignores presses meanwhile, so a double tap is one change.
class OnlineFavoriteButton extends ConsumerStatefulWidget {
  const OnlineFavoriteButton({
    super.key,
    required this.installId,
    required this.card,
  });

  final String installId;
  final OnlineCard card;

  @override
  ConsumerState<OnlineFavoriteButton> createState() =>
      _OnlineFavoriteButtonState();
}

class _OnlineFavoriteButtonState extends ConsumerState<OnlineFavoriteButton> {
  /// The value asked for while a write (or the wait after it) is pending.
  bool? _intended;

  /// The write finished well; the stream has yet to say so.
  bool _written = false;

  /// Identity of the pending write: a write of another row, or a button that
  /// shows another card, never frees this one.
  int _writeNo = 0;
  Timer? _agree;

  bool? get _member => favoriteMemberOf(
    ref.read(onlineFavoriteLocatorsProvider(widget.installId)),
    widget.card.id,
  );

  @override
  void didUpdateWidget(OnlineFavoriteButton old) {
    super.didUpdateWidget(old);
    if (old.card.id != widget.card.id || old.installId != widget.installId) {
      _clear();
    }
  }

  @override
  void dispose() {
    _agree?.cancel();
    super.dispose();
  }

  void _clear() {
    _agree?.cancel();
    _agree = null;
    _writeNo++;
    _written = false;
    _intended = null;
  }

  @override
  Widget build(BuildContext context) {
    final member = ref.watch(
      onlineFavoriteLocatorsProvider(widget.installId)
          .select((s) => favoriteMemberOf(s, widget.card.id)),
    );
    ref.listen(
      onlineFavoriteLocatorsProvider(widget.installId)
          .select((s) => favoriteMemberOf(s, widget.card.id)),
      (_, now) {
        final intended = _intended;
        if (intended == null) return;
        // Unknown again, agreed, or the write is done and the database moved on.
        if (now == null || now == intended || _written) setState(_clear);
      },
    );
    // A view-only song's heart fills once a version is saved: the lookup may
    // still end with nothing.
    final viewOnly = ref.watch(
      onlineCapabilitiesProvider(widget.installId)
          .select((c) => c?.plays == false),
    );
    return FavoriteHeartButton(
      favorite: member == null
          ? false
          : (viewOnly ? member : _intended ?? member),
      onPressed: member == null ? null : _press,
    );
  }

  Future<void> _press() async {
    if (_intended != null && _written) return;
    final current = _member;
    if (current == null) return;
    final intended = !current;
    // Taken before the await: a failure is shown even if the row went away.
    final messenger = ScaffoldMessenger.maybeOf(context);
    final failed = AppLocalizations.of(context).libraryFavoriteFailed;
    final writer = ref.read(onlineTrackWriterProvider);
    final installId = widget.installId;
    final card = widget.card;
    final mine = ++_writeNo;
    setState(() {
      _intended = intended;
      _written = false;
    });
    final container = ProviderScope.containerOf(context, listen: false);
    if (isViewOnlySource(container, installId)) {
      // The whole save, not this button, owns it: the row may scroll away.
      await OnlineMenuActions(
        container,
        installId,
      ).setFavorite(context, card, on: intended);
      if (mounted && _writeNo == mine) setState(_clear);
      return;
    }
    final List<TrackId> ids;
    try {
      ids = await writer.upsertCards(installId, [card]);
    } on Object catch (e) {
      // The type only: a message may hold the plugin's data.
      _log.warning('favourite write failed: ${e.runtimeType}');
      if (messenger != null && messenger.mounted) {
        showAppSnackBarOn(messenger, failed);
      }
      if (mounted && _writeNo == mine) setState(_clear);
      return;
    }
    if (!mounted || _writeNo != mine) return;
    final done = intended
        ? await favoriteAndSay(context, ids)
        : await unfavoriteAndSay(context, ids, singleTitle: card.title);
    if (!mounted || _writeNo != mine) return;
    if (!done) {
      setState(_clear);
      return;
    }
    if (_member == intended) {
      setState(_clear);
      return;
    }
    _written = true;
    _agree = Timer(_agreeLimit, () {
      if (mounted && _writeNo == mine) setState(_clear);
    });
  }
}
