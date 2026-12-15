import 'package:drift/drift.dart' show Value;

import '../../../rust/api/tags.dart';
import '../../domain/scan/title_language.dart';

class RustTitleLanguageDetector implements TitleLanguageDetector {
  const RustTitleLanguageDetector({this.batch = detectTitleLanguages});

  final Future<List<String?>> Function({required List<String> titles}) batch;

  @override
  Future<List<String?>> detect(List<String> titles) async => [
    for (final result in await detectForWrite(titles))
      result.present ? result.value : null,
  ];

  /// Failed chunks omit the column on refresh. A successful null clears it.
  Future<List<Value<String?>>> detectForWrite(List<String> titles) async {
    const size = 500;
    final result = List<Value<String?>>.filled(
      titles.length,
      const Value.absent(),
    );
    for (var start = 0; start < titles.length; start += size) {
      final end = (start + size).clamp(0, titles.length);
      try {
        final codes = await batch(titles: titles.sublist(start, end));
        if (codes.length == end - start) {
          result.setRange(start, end, codes.map(Value<String?>.new));
        }
      } catch (_) {
        // A native failure leaves this chunk unknown. Keep later chunks aligned.
      }
    }
    return result;
  }
}
