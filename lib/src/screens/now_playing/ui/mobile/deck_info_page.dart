import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../foundation/format/date_text.dart';
import '../../../../library/domain/history/history_days.dart';
import '../../../../library/domain/info/release_date.dart';
import '../../../../library/domain/info/song_details.dart';
import '../../../../library/state/info/song_details_providers.dart';
import '../../../../playback/state/playback_providers.dart';
import '../../../../plugins/state/remote_sources_provider.dart';

const deckInfoPage = 'info';

/// Lines of a tile: the name of a fact over the fact.
const double _labelLine = 16;
const double _valueLine = 22;

/// Facts of the current song: one line, or tiles.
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
    if (room.line) {
      return KDeckLine(label: label, text: spoken, icon: KIcons.info);
    }
    final height = room.size.height - KDeckCardLabel.heightIn(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        KDeckCardLabel(label),
        _Tiles(height: height),
      ],
    );
  }
}

typedef _Fact = ({String name, String value, int flex});

/// The facts of the current song as one or two rows of tiles in [height]; a
/// fact the app does not have gets no tile.
class _Tiles extends ConsumerStatefulWidget {
  const _Tiles({required this.height});

  final double height;

  @override
  ConsumerState<_Tiles> createState() => _TilesState();
}

class _TilesState extends ConsumerState<_Tiles> {
  /// What the page last showed: the read stops while it is off screen.
  AsyncValue<SongDetails?> _last = const AsyncValue.loading();

  @override
  Widget build(BuildContext context) {
    final id = ref.watch(nowPlayingProvider.select((n) => n.value?.trackId));
    if (id == null) return const SizedBox.shrink();
    if (KBottomDeck.pageShownOf(context)) {
      _last = ref.watch(songCardDetailsProvider(id));
    }
    final d = _last.value;
    // Not read yet, or still the song before this one.
    if (d == null ? _last.isLoading : d.id != id) {
      return const SizedBox.shrink();
    }
    final l10n = AppLocalizations.of(context);
    final rows = d == null ? const <List<_Fact>>[] : _facts(l10n, d);
    if (rows.isEmpty) return _unknown(context, l10n);

    final scaler = MediaQuery.textScalerOf(context);
    final big = scaler.scale(10) >= 16;
    final words = scaler.scale(_labelLine) + scaler.scale(_valueLine);
    final tile = math.max(
      0.0,
      math.min(
        math.max(62.0, (words + 2 - 1e-6).ceilToDouble()),
        widget.height - 2,
      ),
    );
    final two = 2 + 2 * tile + KSpace.x2 <= widget.height;
    return Padding(
      padding: const EdgeInsets.fromLTRB(KSpace.x4, 2, KSpace.x4, 0),
      child: Column(
        children: [
          for (final (i, row) in rows.take(two ? 2 : 1).indexed)
            Padding(
              padding: EdgeInsets.only(top: i == 0 ? 0 : KSpace.x2),
              child: SizedBox(
                height: tile,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Large text has room for two, alike.
                    for (final (j, fact)
                        in (big ? row.take(2) : row).indexed) ...[
                      if (j > 0) const SizedBox(width: KSpace.x2),
                      Expanded(
                        flex: big ? 1 : fact.flex,
                        child: _Tile(fact, named: tile >= words),
                      ),
                    ],
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _unknown(BuildContext context, AppLocalizations l10n) => Padding(
    padding: const EdgeInsets.fromLTRB(KSpace.x6, KSpace.x1, KSpace.x6, 0),
    child: Text(
      l10n.libraryInfoUnknown,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: Theme.of(context).textTheme.titleMedium,
    ),
  );

  /// The rows of tiles the song has, empty ones left out.
  List<List<_Fact>> _facts(AppLocalizations l10n, SongDetails d) {
    _Fact? fact(String name, String? value, {int flex = 1}) =>
        value == null || value.isEmpty
        ? null
        : (name: name, value: value, flex: flex);
    final released = d.releaseDate;
    final year = d.year ?? released?.year;
    final remote = d.remote;
    final List<List<_Fact?>> rows;
    if (remote != null) {
      final source = ref.watch(
        remoteSourcesProvider.select((s) => s.nameOf(remote.installId)),
      );
      rows = [
        [
          fact(l10n.libraryInfoGroupSource, source),
          fact(l10n.libraryInfoReleased, _released(released, year)),
        ],
      ];
    } else {
      final last = d.lastPlayedAt;
      rows = [
        [
          fact(l10n.libraryInfoAlbum, d.album, flex: 2),
          fact(
            l10n.libraryInfoPlayCount,
            d.playCount > 0 ? '${d.playCount}' : null,
          ),
          fact(l10n.librarySortYear, year?.toString()),
        ],
        [
          fact(l10n.libraryInfoGenre, d.genre),
          fact(
            l10n.libraryInfoLastPlayed,
            last == null ? null : _listenDay(l10n, last),
          ),
          fact(
            l10n.libraryInfoAdded,
            dayText(DateTime.fromMillisecondsSinceEpoch(d.addedAt)),
          ),
        ],
      ];
    }
    return [
      for (final row in rows)
        if (row.nonNulls.toList() case final facts when facts.isNotEmpty) facts,
    ];
  }
}

/// The whole date where the tag gave one, else the year.
String? _released(ReleaseDate? date, int? year) {
  if (date case ReleaseDate(:final month?, :final day?)) {
    return dayText(DateTime(date.year, month, day));
  }
  return year?.toString();
}

/// "Today" / "Yesterday", else the date.
String _listenDay(AppLocalizations l10n, int epochMs) {
  final at = DateTime.fromMillisecondsSinceEpoch(epochMs);
  return switch (dayLabelKind(localDay(at), localDay(DateTime.now()))) {
    DayLabelKind.today => l10n.historyDayToday,
    DayLabelKind.yesterday => l10n.historyDayYesterday,
    _ => dayText(at),
  };
}

class _Tile extends StatelessWidget {
  const _Tile(this.fact, {required this.named});

  final _Fact fact;

  /// Whether there is room for the name over the value.
  final bool named;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ink = theme.colorScheme.onSurface;
    Widget line(String text, TextStyle style) => Text(
      text,
      maxLines: 1,
      softWrap: false,
      overflow: TextOverflow.ellipsis,
      style: style,
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        color: ink.withValues(alpha: 0.07),
        borderRadius: KRadius.sm,
      ),
      child: ClipRect(
        child: OverflowBox(
          maxHeight: double.infinity,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: KSpace.x3),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (named)
                  line(
                    fact.name,
                    theme.textTheme.labelMedium!.copyWith(
                      height: _labelLine / 12,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                line(
                  fact.value,
                  theme.textTheme.titleMedium!.copyWith(
                    height: _valueLine / 16,
                    fontWeight: FontWeight.w700,
                    color: ink,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
