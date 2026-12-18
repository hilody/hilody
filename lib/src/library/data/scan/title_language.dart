import 'package:drift/drift.dart' show Value;
import 'package:logging/logging.dart';

import '../../../rust/api/tags.dart';
import '../../../rust/frb_generated.dart' show RustLib;
import '../../domain/scan/title_language.dart';

final _log = Logger('library.scan.title_language');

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
    if (identical(batch, detectTitleLanguages) &&
        !RustLib.instance.initialized) {
      return result;
    }
    for (var start = 0; start < titles.length; start += size) {
      final end = (start + size).clamp(0, titles.length);
      try {
        final codes = await batch(titles: titles.sublist(start, end));
        if (codes.length == end - start) {
          result.setRange(start, end, codes.map(Value<String?>.new));
        }
      } on Exception catch (e) {
        // A native failure leaves this chunk unknown. Keep later chunks aligned.
        _log.warning('title language detection failed (${e.runtimeType})');
      }
    }
    return result;
  }
}
