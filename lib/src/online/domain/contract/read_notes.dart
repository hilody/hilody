import 'contract_limits.dart';

/// A raw array is walked at most `cap * maxRawWalk` entries.
const maxRawWalk = 4;

/// The app-log line for dropped parts, or null when nothing was dropped.
String? dropSummary(List<String> texts, int dropped) {
  final count = texts.length + dropped;
  if (count == 0) return null;
  return '$count dropped: ${texts.take(5).join('; ')}';
}

/// Collects what a reader dropped: a position and a fixed reason, never
/// plugin text. Keeps the first [maxNoteTexts] texts and counts the rest.
class ReadNotes {
  final List<String> _texts = [];
  int _dropped = 0;

  void add(String note) {
    if (_texts.length < maxNoteTexts) {
      _texts.add(note);
    } else {
      _dropped++;
    }
  }

  List<String> get texts => List.unmodifiable(_texts);

  /// Notes past the limit, counted only.
  int get dropped => _dropped;

  String? summary() => dropSummary(_texts, _dropped);
}
