import '../../../plugins/domain/package/plugin_kind.dart';
import '../../domain/reading/romanize_script_io.dart';
import '../../domain/translation/translate_input.dart';
import '../../domain/translation/translate_output.dart';
import '../reading/ruby_json_codec.dart';
import 'translate_runner.dart';

/// The `romanize.lines` script of an `ai-translate` plugin. A chunk's `texts` hold,
/// per sent line, the JSON of its reading (`decodeLineReading`), or `''` when
/// the line was unusable: answered, so it is not sent again.
class RomanizeScript implements ChunkScript {
  const RomanizeScript();

  @override
  String get name => 'romanize.lines';

  @override
  Set<PluginKind> get kinds => const {PluginKind.aiTranslate};

  /// [to] is the language of the lyrics; [song] is never sent.
  @override
  Map<String, Object?> input(
    List<String> lines,
    String to, {
    SongContext? song,
    List<String>? allLines,
  }) => buildRomanizeInput(lines, to, allLines: allLines);

  @override
  TranslateOutput read(String json, List<String> sent, String to) {
    switch (readRomanizeOutput(json, sent, to)) {
      case RomanizeRejected(:final reason):
        return TranslateRejected(reason);
      case RomanizeLines(:final lines):
        final texts = {
          for (final MapEntry(:key, :value) in lines.entries)
            key: value == null ? '' : encodeLineReading(value),
        };
        return TranslateChunk(
          texts: texts,
          detected: const {},
          // Nothing usable counts as an echo, so a 429 behind it is reported
          // instead of caching blank lines.
          isEcho: texts.values.every((t) => t.isEmpty),
        );
    }
  }
}
