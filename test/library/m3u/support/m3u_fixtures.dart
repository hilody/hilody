import 'package:kanaru/src/storage/data/m3u/m3u_line_resolver.dart';
import 'package:kanaru/src/storage/domain/m3u/m3u_parse.dart';

/// A resolved line: [path] for a found file, else [reason] (and optionally
/// [candidate]).
M3uResolvedLine rline(
  String text, {
  String? path,
  String? candidate,
  M3uUnresolvedReason? reason,
  M3uExtInf? extinf,
  int line = 1,
}) => M3uResolvedLine(
  M3uEntry(line: line, text: text, extinf: extinf),
  path: path,
  candidatePath: candidate,
  reason: reason,
);
