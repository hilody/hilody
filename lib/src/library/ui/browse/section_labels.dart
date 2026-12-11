import 'package:kanaru_ui/kanaru_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../domain/browse/list_sections.dart';

/// Text of one group of a sorted list (`#`, `?`, a letter, `12/2026`, a year,
/// a duration / play / size band, `Disc 2`). The one place that turns a
/// [SectionKey] into words: the fast scroller only ever sees these strings.
String sectionLabel(SectionKey key, AppLocalizations l10n) => switch (key) {
  LetterSection(:final letter) => letter,
  OtherSection() => '#',
  MissingSection() => '?',
  YearSection(:final year) => '$year',
  MonthSection(:final year, :final month) =>
    '${month.toString().padLeft(2, '0')}/$year',
  DurationSection(:final band) => _duration(band, l10n),
  PlaysSection(:final band) => _plays(band, l10n),
  CountSection(:final band) => _count(band, l10n),
  DiscSection(:final disc) => l10n.libraryGroupDisc(disc),
};

/// The runs of [targets] (one [ListSections] per list sliver, in scroll
/// order) as fast-scroll groups over the global row index: each target starts
/// where the one before ends. Runs of the same label that touch merge into
/// one; a label that comes back later keeps a cell of its own. A target with
/// no runs counts no rows, so give every target of a list its groups or none
/// of them. Empty when no target has a run.
KFastScrollSections toFastScrollSections(
  List<ListSections> targets,
  AppLocalizations l10n,
) {
  final sections = <KFastScrollSection>[];
  var offset = 0;
  var alphabet = true;
  for (final target in targets) {
    for (final run in target.runs) {
      if (run.key is! LetterSection &&
          run.key is! OtherSection &&
          run.key is! MissingSection) {
        alphabet = false;
      }
      final label = sectionLabel(run.key, l10n);
      final first = offset + run.firstIndex;
      final last = sections.isEmpty ? null : sections.last;
      if (last != null &&
          last.label == label &&
          last.firstIndex + last.count == first) {
        sections[sections.length - 1] = KFastScrollSection(
          label: label,
          firstIndex: last.firstIndex,
          count: last.count + run.count,
        );
      } else {
        sections.add(
          KFastScrollSection(label: label, firstIndex: first, count: run.count),
        );
      }
    }
    offset += target.total;
  }
  return KFastScrollSections(
    sections: List.unmodifiable(sections),
    alphabet: alphabet && sections.isNotEmpty,
  );
}

/// `a+` for the top band, `a-b` for the others (`a` when the band is one
/// value); [mins] are the descending lower edges and [i] the band's index.
String _band(
  List<int> mins,
  int i,
  String Function(int) atLeast,
  String Function(int from, int to) range,
) {
  if (i == 0) return atLeast(mins[0]);
  final from = mins[i];
  final to = mins[i - 1] - 1;
  return from == to ? '$from' : range(from, to);
}

String _duration(DurationBand band, AppLocalizations l10n) {
  final i = band.index;
  const mins = durationBandMinutes;
  if (i == 0) return l10n.libraryGroupDurationBelow(mins[0]);
  if (i == mins.length) return l10n.libraryGroupDurationFrom(mins[i - 1]);
  return l10n.libraryGroupDurationBetween(mins[i - 1], mins[i]);
}

String _plays(PlayBand band, AppLocalizations l10n) {
  if (band == PlayBand.none) return l10n.libraryGroupPlaysNone;
  return _band(
    playBandMins,
    band.index,
    l10n.libraryGroupPlaysAtLeast,
    l10n.libraryGroupPlaysRange,
  );
}

String _count(CountBand band, AppLocalizations l10n) {
  String bandOf(List<int> mins, int i) => _band(
    mins,
    i,
    l10n.libraryGroupCountAtLeast,
    l10n.libraryGroupCountRange,
  );
  return switch (band) {
    CountBand.songs100 ||
    CountBand.songs50 ||
    CountBand.songs10 ||
    CountBand.songs2 => bandOf(songCountBandMins, band.index),
    CountBand.songs1 => '1',
    CountBand.albums10 ||
    CountBand.albums5 ||
    CountBand.albums2 ||
    CountBand.albums1 => bandOf(albumCountBandMins, band.index - 5),
    CountBand.albums0 => l10n.libraryGroupNoAlbum,
  };
}
