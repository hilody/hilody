import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../library/domain/history/history_days.dart';
import '../../../../library/domain/info/song_details.dart';
import '../../../../library/state/info/song_details_providers.dart';
import '../../../../library/ui/info/song_info_formats.dart';
import '../../../../playback/state/playback_providers.dart';
import '../../../../plugins/state/remote_sources_provider.dart';

const deckInfoPage = 'info';

/// How many rows of a tall page fit under its first one in [height].
int deckRowsUnder(BuildContext context, double height) {
  final scaler = MediaQuery.textScalerOf(context);
  final first = KBottomDeck.firstRowHeight(scaler, Theme.of(context).textTheme);
  // The last row may run 2 past the card, under its fade.
  return ((height - first + 2) / KBottomDeck.extraRowHeight(scaler))
      .floor()
      .clamp(0, 8);
}

/// Facts of the current song.
class DeckInfoPage extends KDeckPage {
  const DeckInfoPage({
    required this.label,
    required this.spoken,
    required this.onOpen,
  });

  @override
  String get id => deckInfoPage;

  @override
  final String label;

  @override
  final String? spoken;

  @override
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context, KDeckRoom room) {
    Widget line({bool two = false}) =>
        KDeckLine(label: label, text: spoken, icon: KIcons.info, twoLines: two);
    if (room.line) return line();
    final count = deckRowsUnder(context, room.size.height);
    if (count == 0) {
      final compact =
          KBottomDeck.heightOf(
            scaler: MediaQuery.textScalerOf(context),
            text: Theme.of(context).textTheme,
            bottomInset: 0,
          ) -
          KBottomDeck.headHeight;
      return Align(
        alignment: Alignment.topCenter,
        child: SizedBox(height: compact, child: line()),
      );
    }
    return KDeckTall(
      first: line(two: true),
      rows: [_InfoRows(count: count)],
    );
  }
}

/// "today" / "yesterday" inside a sentence, else the date.
String _listenDay(AppLocalizations l10n, int epochMs) {
  final day = localDay(DateTime.fromMillisecondsSinceEpoch(epochMs));
  return switch (dayLabelKind(day, localDay(DateTime.now()))) {
    DayLabelKind.today => l10n.historyDayToday.toLowerCase(),
    DayLabelKind.yesterday => l10n.historyDayYesterday.toLowerCase(),
    _ => formatInfoDay(epochMs, l10n.localeName),
  };
}

/// The further facts of the current song under the tall Info page, at most
/// [count]; a fact the app does not have is left out.
class _InfoRows extends ConsumerStatefulWidget {
  const _InfoRows({required this.count});

  final int count;

  @override
  ConsumerState<_InfoRows> createState() => _InfoRowsState();
}

class _InfoRowsState extends ConsumerState<_InfoRows> {
  /// What the page last showed: the read stops while it is off screen.
  SongDetails? _last;

  @override
  Widget build(BuildContext context) {
    final id = ref.watch(nowPlayingProvider.select((n) => n.value?.trackId));
    if (id == null) return const SizedBox.shrink();
    if (KBottomDeck.pageShownOf(context)) {
      _last = ref.watch(songCardDetailsProvider(id)).value ?? _last;
    }
    final d = _last;
    if (d == null || d.id != id) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context);
    final locale = l10n.localeName;
    final remote = d.remote;
    final released = d.releaseDate;
    final year = d.year ?? released?.year;
    final List<String?> facts;
    if (remote != null) {
      final name = ref.watch(
        remoteSourcesProvider.select((s) => s.nameOf(remote.installId)),
      );
      final date = released != null
          ? formatReleaseDate(released)
          : year?.toString();
      facts = [
        name == null ? null : l10n.playbackDeckSource(name),
        date == null ? null : l10n.playbackDeckPublished(date),
      ];
    } else {
      final last = d.lastPlayedAt;
      final genre = d.genre;
      final what = [
        if (year != null) l10n.playbackDeckYear('$year'),
        if (genre != null && genre.isNotEmpty) genre,
      ];
      facts = [
        last == null
            ? null
            : l10n.playbackDeckLastPlayed(_listenDay(l10n, last)),
        what.isEmpty ? null : what.join(' · '),
        l10n.playbackDeckAdded(formatInfoDay(d.addedAt, locale)),
      ];
    }
    return Column(
      children: [
        for (final fact in facts.nonNulls.take(widget.count))
          KDeckRow(text: fact),
      ],
    );
  }
}
