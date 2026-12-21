import '../../../database/tables.dart';
import '../../domain/online/online_rows.dart';
import '../../domain/online/online_text.dart';
import '../../domain/online/plugin_output.dart' show romanizedTextTooLarge;
import '../../domain/online/plugin_reading_reader.dart';
import '../lyrics_parse_jobs.dart';
import '../reading/ruby_json_codec.dart';

OnlineText? _parse({
  required String? synced,
  required String? plain,
  required String? romanizedText,
  required String? romanizedLanguage,
  required String? rubyJson,
  required String providerId,
  String? pluginName,
}) {
  final base = parseOnlineText(synced: synced, plain: plain);
  if (base == null) return null;
  if (romanizedText == null && rubyJson == null) return base;

  final cleanedRom =
      romanizedText != null && !romanizedTextTooLarge(romanizedText)
      ? cleanPluginRomanizedText(romanizedText)
      : null;
  final romByText = cleanedRom != null
      ? alignRomanizedLines(lyrics: base, romanizedData: cleanedRom)
      : const <String, String>{};
  final rubyByText = decodeRubyJson(rubyJson);
  final reading = buildPluginLyricsReading(
    lyrics: base,
    providerId: providerId,
    pluginName: pluginName,
    declaredLanguage: romanizedLanguage,
    romanizedByText: romByText,
    rubyByText: rubyByText,
  );
  if (reading == null) return base;
  return OnlineText(
    base.lines,
    synced: base.synced,
    timedPlainText: base.timedPlainText,
    reading: reading,
  );
}

/// Parses the text and optional reading columns of a row; payloads above
/// [lyricsIsolateThreshold] (including `romanized_text` and `ruby_json`) are
/// parsed through [run], off the calling isolate.
Future<OnlineText?> _parseRow({
  required String? synced,
  required String? plain,
  required String? romanizedText,
  required String? romanizedLanguage,
  required String? rubyJson,
  required String providerId,
  String? pluginName,
  required IsolateRunner run,
}) {
  final size =
      (synced?.length ?? 0) +
      (plain?.length ?? 0) +
      (romanizedText?.length ?? 0) +
      (rubyJson?.length ?? 0);
  return size > lyricsIsolateThreshold
      ? run(
          () => _parse(
            synced: synced,
            plain: plain,
            romanizedText: romanizedText,
            romanizedLanguage: romanizedLanguage,
            rubyJson: rubyJson,
            providerId: providerId,
            pluginName: pluginName,
          ),
        )
      : Future.value(
          _parse(
            synced: synced,
            plain: plain,
            romanizedText: romanizedText,
            romanizedLanguage: romanizedLanguage,
            rubyJson: rubyJson,
            providerId: providerId,
            pluginName: pluginName,
          ),
        );
}

/// The kept copy as the resolver reads it, text and readings parsed off the UI
/// isolate when large.
Future<OnlinePick> pickOfRow(
  LyricsPinRow row, [
  IsolateRunner run = runInIsolate,
]) async => OnlinePick(
  providerId: row.providerId,
  providerName: row.providerName,
  remoteId: row.remoteId,
  text: await _parseRow(
    synced: row.syncedText,
    plain: row.plainText,
    romanizedText: row.romanizedText,
    romanizedLanguage: row.romanizedLanguage,
    rubyJson: row.rubyJson,
    providerId: row.providerId,
    pluginName: row.providerName,
    run: run,
  ),
  instrumental: row.instrumental,
  remoteDurationMs: row.remoteDurationMs,
);

/// A cache row as the resolver reads it, text and readings parsed off the UI
/// isolate when large.
Future<OnlineCacheEntry> entryOfRow(
  OnlineLyricsRow row, [
  IsolateRunner run = runInIsolate,
]) async => OnlineCacheEntry(
  providerId: row.providerId,
  fetchedAt: DateTime.fromMillisecondsSinceEpoch(row.fetchedAt),
  found: row.status == OnlineLyricsStatus.found,
  remoteId: row.remoteId,
  text: await _parseRow(
    synced: row.syncedText,
    plain: row.plainText,
    romanizedText: row.romanizedText,
    romanizedLanguage: row.romanizedLanguage,
    rubyJson: row.rubyJson,
    providerId: row.providerId,
    run: run,
  ),
  instrumental: row.instrumental,
  remoteDurationMs: row.remoteDurationMs,
);
