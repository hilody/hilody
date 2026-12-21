import 'dart:collection';

import '../../foundation/async/cancel_token.dart';
import '../../rust/api/error.dart';
import '../../rust/api/text.dart';
import '../domain/line_reading.dart';
import '../domain/reading_segment.dart';
import '../domain/romanizer.dart';
import '../domain/ruby_span.dart';

/// Native bridge call behind [RomanizerNative], injectable for unit tests.
typedef RomanizeLinesFn = Future<List<LineReadingDto?>> Function(
  List<String> texts,
  TextLangDto lang, {
  CancelToken? cancel,
});

/// [Romanizer] backed by the Rust `hilody_text` engine via `hilody_bridge`.
///
/// Phase 2a implements [ReadingLang.ko]; [ReadingLang.ja] and [ReadingLang.zh]
/// return empty readings until Phases 2b and 2c wire dictionary-backed engines.
class RomanizerNative implements Romanizer {
  RomanizerNative({RomanizeLinesFn? romanizeLinesFn})
    : _romanize = romanizeLinesFn ?? _callBridge;

  final RomanizeLinesFn _romanize;

  @override
  Future<Map<String, LineReading>> read(
    List<String> texts,
    ReadingLang lang, {
    CancelToken? cancel,
  }) async {
    if (texts.isEmpty || (cancel?.isCancelled ?? false)) {
      return const {};
    }

    // shortcut: Japanese (lindera) and Chinese engines land in Phases 2b/2c.
    if (lang != ReadingLang.ko) {
      return const {};
    }

    // Deduplicate lines while preserving order so repeated chorus lines are
    // romanized once.
    final unique = LinkedHashSet<String>.of(texts).toList(growable: false);

    final List<LineReadingDto?> dtos;
    try {
      dtos = await _romanize(unique, TextLangDto.ko, cancel: cancel);
    } on NativeError catch (e) {
      if (e.kind == NativeErrorKind.cancelled) {
        return const {};
      }
      rethrow;
    }

    if (cancel?.isCancelled ?? false) {
      return const {};
    }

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
    return Map<String, LineReading>.unmodifiable(result);
  }

  static Future<List<LineReadingDto?>> _callBridge(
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
