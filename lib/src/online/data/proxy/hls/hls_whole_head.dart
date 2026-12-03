import '../upstream_fetch.dart' show headerOf;

/// What a `200` / `206` head promises about its body.
sealed class WholeLength {
  const WholeLength();
}

final class WholeLengthKnown extends WholeLength {
  const WholeLengthKnown(this.bytes);

  /// Null: the answer did not say.
  final int? bytes;
}

final class WholeLengthTooBig extends WholeLength {
  const WholeLengthTooBig();
}

final class WholeLengthBad extends WholeLength {
  const WholeLengthBad();
}

/// The body length the answer promises, or why it is unusable.
WholeLength expectedWholeLength(
  int status,
  List<(String, String)> headers,
  int cap,
) {
  if (status == 206) {
    final range = RegExp(r'^bytes (\d+)-(\d+)/(\d+)$')
        .firstMatch(headerOf(headers, 'content-range')?.trim() ?? '');
    if (range == null) return const WholeLengthBad();
    final first = int.tryParse(range[1]!);
    final last = int.tryParse(range[2]!);
    final total = int.tryParse(range[3]!);
    if (first != 0 || last == null || total == null || last >= total) {
      return const WholeLengthBad();
    }
    if (total > cap) return const WholeLengthTooBig();
    // We asked for 0..cap-1 and total <= cap, so a whole answer ends at
    // total - 1; a server that caps range answers sends a cut-short resource.
    if (last != total - 1) return const WholeLengthBad();
    return WholeLengthKnown(last + 1);
  }
  if (status != 200) return const WholeLengthBad();
  final raw = headerOf(headers, 'content-length')?.trim();
  if (raw == null) return const WholeLengthKnown(null);
  final length = int.tryParse(raw);
  if (length == null || length < 0) return const WholeLengthBad();
  return length > cap ? const WholeLengthTooBig() : WholeLengthKnown(length);
}
