import 'dart:collection';

import '../../foundation/async/cancel_token.dart';
import '../../rust/api/error.dart';
import '../../rust/api/text.dart';
import '../domain/line_reading.dart';
import '../domain/radicals.dart';
import '../domain/reading_segment.dart';
import '../domain/romanizer.dart';
import '../domain/ruby_span.dart';
import 'dict_engine.dart';

/// Native bridge call behind [RomanizerNative], injectable for unit tests.
typedef RomanizeLinesFn = Future<ReadingBatchDto> Function(
  List<String> texts,
  TextLangDto lang, {
  CancelToken? cancel,
});

/// Version of the readings [RomanizerNative] produces; stored readings of
/// another one are read again. The suffix counts changes on this side of the
/// bridge (folding radicals).
String textEngineVersion() => '${readingVersion()}-radicals';

/// [Romanizer] backed by the Rust `hilody_text` engine via `hilody_bridge`.
class RomanizerNative implements Romanizer {
  RomanizerNative({RomanizeLinesFn? romanizeLinesFn, this.dictionaries})
    : _romanize = romanizeLinesFn ?? _callBridge;

  final RomanizeLinesFn _romanize;

  /// Loads dictionaries before a batch that can use one. Looked up per read:
  /// Korean never needs it.
  final DictEngine Function()? dictionaries;

  @override
  Future<ReadingBatch> read(
    List<String> texts,
    ReadingLang lang, {
    CancelToken? cancel,
  }) async {
    if (texts.isEmpty || (cancel?.isCancelled ?? false)) {
      return ReadingBatch.empty;
    }

    final nativeLang = switch (lang) {
      ReadingLang.ja => TextLangDto.ja,
      ReadingLang.zh => TextLangDto.zh,
      ReadingLang.ko => TextLangDto.ko,
    };

    // Deduplicate lines while preserving order so repeated chorus lines are
    // romanized once.
    final unique = LinkedHashSet<String>.of(texts).toList(growable: false);

    final ReadingBatchDto batch;
    try {
      Future<ReadingBatchDto> call() async => (cancel?.isCancelled ?? false)
          ? const ReadingBatchDto(lines: [], usedDictionary: false)
          // The engine knows no radicals. Offsets stay those of the original.
          : await _romanize(
              [for (final text in unique) foldRadicals(text)],
              nativeLang,
              cancel: cancel,
            );
      final engine = lang.needsDictionary ? dictionaries?.call() : null;
      batch = engine == null
          ? await call()
          : await engine.read(lang, call, cancel: cancel);
    } on NativeError catch (e) {
      if (e.kind == NativeErrorKind.cancelled) {
        return ReadingBatch.empty;
      }
      rethrow;
    }

    if (cancel?.isCancelled ?? false) {
      return ReadingBatch.empty;
    }

    final dtos = batch.lines;
    final result = <String, LineReading>{};
    final count = dtos.length < unique.length ? dtos.length : unique.length;
    for (var i = 0; i < count; i++) {
      final dto = dtos[i];
      if (dto == null) continue;
      final sourceText = unique[i];
      final reading = _mapReading(sourceText, dto);
      if (!reading.isEmpty) {
        result[sourceText] = reading;
      }
    }
    return ReadingBatch(
      lines: Map<String, LineReading>.unmodifiable(result),
      usedDictionary: batch.usedDictionary,
    );
  }

  static Future<ReadingBatchDto> _callBridge(
    List<String> texts,
    TextLangDto lang, {
    CancelToken? cancel,
  }) async {
    final job = RomanizeJob();
    final unlisten = cancel?.listen(job.cancel);
    try {
      return await romanizeLines(texts: texts, lang: lang, job: job);
    } finally {
      unlisten?.call();
      job.dispose();
    }
  }

  static LineReading _mapReading(String sourceText, LineReadingDto dto) {
    return LineReading.sanitized(
      sourceText: sourceText,
      ruby: [
        for (final span in dto.ruby)
          RubySpan(start: span.start, end: span.end, text: span.text),
      ],
      text: dto.text,
      segments: [
        for (final seg in dto.segments)
          ReadingSegment(
            srcStart: seg.srcStart,
            srcEnd: seg.srcEnd,
            readStart: seg.readStart,
            readEnd: seg.readEnd,
          ),
      ],
    );
  }
}
