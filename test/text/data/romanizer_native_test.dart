import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/foundation/async/cancel_token.dart';
import 'package:hilody/src/rust/api/error.dart';
import 'package:hilody/src/rust/api/text.dart';
import 'package:hilody/src/text/data/romanizer_native.dart';
import 'package:hilody/src/text/domain/line_reading.dart';
import 'package:hilody/src/text/domain/reading_segment.dart';
import 'package:hilody/src/text/domain/romanizer.dart';

void main() {
  group('RomanizerNative', () {
    test('reads radicals as their ideographs, keyed and placed by the '
        'original line', () async {
      // Kangxi "two", "man", "sun" and the supplement radical "mother".
      const line = '\u2F06\u2F08の\u2F47と\u2E9F';
      List<String>? sent;
      final romanizer = RomanizerNative(
        romanizeLinesFn: (texts, lang, {cancel}) async {
          sent = texts;
          return const ReadingBatchDto(
            usedDictionary: true,
            lines: [
              LineReadingDto(
                ruby: [RubySpanDto(start: 0, end: 2, text: 'ふたり')],
                text: 'futari no hi to haha',
                segments: [],
              ),
            ],
          );
        },
      );

      final batch = await romanizer.read(const [line], ReadingLang.ja);

      expect(sent, ['二人の日と母']);
      expect(sent!.single.length, line.length);
      expect(batch.lines[line]?.ruby.single.end, 2);
    });

    test('forwards Japanese and Chinese to the bridge', () async {
      final sent = <TextLangDto>[];
      final romanizer = RomanizerNative(
        romanizeLinesFn: (texts, lang, {cancel}) async {
          sent.add(lang);
          return ReadingBatchDto(
            usedDictionary: true,
            lines: [
              LineReadingDto(
                ruby: const [],
                text: lang == TextLangDto.ja ? 'yozorano星' : 'nǐhǎo shìjiè',
                segments: const [],
              ),
            ],
          );
        },
      );

      final ja = await romanizer.read(const ['夜空の星'], ReadingLang.ja);
      expect(ja.usedDictionary, isTrue);
      expect(ja.lines['夜空の星']?.text, 'yozorano星');
      final zh = await romanizer.read(const ['你好世界'], ReadingLang.zh);
      expect(zh.lines['你好世界']?.text, 'nǐhǎo shìjiè');
      expect(sent, [TextLangDto.ja, TextLangDto.zh]);
    });

    test(
      'deduplicates ko lines, maps DTOs, and omits null/empty entries',
      () async {
        List<String>? sentTexts;
        TextLangDto? sentLang;

        final romanizer = RomanizerNative(
          romanizeLinesFn: (texts, lang, {cancel}) async {
            sentTexts = texts;
            sentLang = lang;
            return const ReadingBatchDto(
              usedDictionary: false,
              lines: [
                LineReadingDto(
                  ruby: [],
                  text: 'saranghae',
                  segments: [
                    ReadingSegmentDto(
                      srcStart: 0,
                      srcEnd: 3,
                      readStart: 0,
                      readEnd: 9,
                    ),
                  ],
                ),
                null,
                LineReadingDto(ruby: [], text: '   ', segments: []),
              ],
            );
          },
        );

        final result = await romanizer.read(const [
          '사랑해',
          'English only',
          '사랑해',
          'blank',
        ], ReadingLang.ko);

        expect(sentLang, TextLangDto.ko);
        expect(sentTexts, const ['사랑해', 'English only', 'blank']);
        expect(result.usedDictionary, isFalse);
        expect(result.lines, {
          '사랑해': const LineReading(
            text: 'saranghae',
            segments: [
              ReadingSegment(srcStart: 0, srcEnd: 3, readStart: 0, readEnd: 9),
            ],
          ),
        });
      },
    );

    test(
      'sanitizes out-of-bounds segments from bridge without throwing',
      () async {
        final romanizer = RomanizerNative(
          romanizeLinesFn: (texts, lang, {cancel}) async =>
              const ReadingBatchDto(
                usedDictionary: false,
                lines: [
                  LineReadingDto(
                    ruby: [],
                    text: 'bogo',
                    segments: [
                      ReadingSegmentDto(
                        srcStart: 0,
                        srcEnd: 99,
                        readStart: 0,
                        readEnd: 4,
                      ),
                    ],
                  ),
                ],
              ),
        );

        final result = await romanizer.read(const ['보고'], ReadingLang.ko);
        expect(result.lines['보고']?.text, 'bogo');
        expect(result.lines['보고']?.segments, isEmpty);
      },
    );

    test('skips bridge call when token is already cancelled', () async {
      var calls = 0;
      final romanizer = RomanizerNative(
        romanizeLinesFn: (texts, lang, {cancel}) async {
          calls++;
          return const ReadingBatchDto(lines: [], usedDictionary: false);
        },
      );

      final cancel = CancelToken()..cancel();
      final result = await romanizer.read(
        const ['사랑해'],
        ReadingLang.ko,
        cancel: cancel,
      );

      expect(result, ReadingBatch.empty);
      expect(calls, 0);
    });

    test(
      'returns empty map when bridge throws cancelled NativeError',
      () async {
        final romanizer = RomanizerNative(
          romanizeLinesFn: (texts, lang, {cancel}) async {
            throw const NativeError(
              kind: NativeErrorKind.cancelled,
              detail: 'romanization cancelled',
              transient: true,
            );
          },
        );

        final result = await romanizer.read(const ['사랑해'], ReadingLang.ko);
        expect(result, ReadingBatch.empty);
      },
    );

    test('drops results if cancelled while bridge call is in flight', () async {
      final completer = Completer<ReadingBatchDto>();
      final cancel = CancelToken();

      final romanizer = RomanizerNative(
        romanizeLinesFn: (texts, lang, {cancel}) => completer.future,
      );

      final future = romanizer.read(
        const ['사랑해'],
        ReadingLang.ko,
        cancel: cancel,
      );
      cancel.cancel();
      completer.complete(
        const ReadingBatchDto(
          usedDictionary: true,
          lines: [LineReadingDto(ruby: [], text: 'saranghae', segments: [])],
        ),
      );

      expect(await future, ReadingBatch.empty);
    });

    test('rethrows non-cancelled NativeError', () async {
      final romanizer = RomanizerNative(
        romanizeLinesFn: (texts, lang, {cancel}) async {
          throw const NativeError(
            kind: NativeErrorKind.panic,
            detail: 'unexpected',
            transient: false,
          );
        },
      );

      await expectLater(
        () => romanizer.read(const ['사랑해'], ReadingLang.ko),
        throwsA(
          isA<NativeError>().having(
            (e) => e.kind,
            'kind',
            NativeErrorKind.panic,
          ),
        ),
      );
    });
  });
}
