/// One run of rows that share a label (a letter, a year, a size band).
class KFastScrollSection {
  const KFastScrollSection({
    required this.label,
    required this.firstIndex,
    required this.count,
  });

  final String label;

  /// Global index (over every target) of the first row of the run.
  final int firstIndex;
  final int count;
}

/// The runs a list is cut into, in row order. Runs are contiguous: each one
/// starts where the one before it ends. Knows only strings and ints.
class KFastScrollSections {
  KFastScrollSections({required this.sections, this.alphabet = false})
    : total = sections.isEmpty
          ? 0
          : sections.last.firstIndex + sections.last.count;

  final List<KFastScrollSection> sections;

  /// True when the labels are letters (`#`, A to Z, `?`): the jump sheet then
  /// shows the fixed letter grid instead of the runs that exist.
  final bool alphabet;

  /// Rows covered by all runs.
  final int total;

  bool get isEmpty => sections.isEmpty;

  /// Index into [sections] of the run holding row [index]. Rows before the
  /// first run belong to it, rows past the last belong to the last. -1 when
  /// there are no runs.
  int sectionIndexAt(int index) {
    if (sections.isEmpty) return -1;
    var lo = 0;
    var hi = sections.length - 1;
    while (lo < hi) {
      final mid = (lo + hi + 1) >> 1;
      if (sections[mid].firstIndex <= index) {
        lo = mid;
      } else {
        hi = mid - 1;
      }
    }
    return lo;
  }

  /// Label of the run holding row [index]; null when there are no runs.
  String? labelAt(int index) {
    final i = sectionIndexAt(index);
    return i < 0 ? null : sections[i].label;
  }

  /// Index into [sections] of the first run labelled [label], or -1.
  int sectionIndexOfLabel(String label) =>
      sections.indexWhere((s) => s.label == label);
}
