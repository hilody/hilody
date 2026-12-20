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
    test('forwards Japanese to the bridge and skips Chinese', () async {
      var calls = 0;
      final romanizer = RomanizerNative(
        romanizeLinesFn: (texts, lang, {cancel}) async {
          calls++;
          expect(lang, TextLangDto.ja);
          return const [LineReadingDto(ruby: [], text: '夜空no星', segments: [])];
        },
      );

      final ja = await romanizer.read(const ['夜空の星'], ReadingLang.ja);
      expect(ja['夜空の星']?.text, '夜空no星');
      expect(await romanizer.read(const ['你好世界'], ReadingLang.zh), isEmpty);
      expect(calls, 1);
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
            return const [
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
            ];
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
        expect(result, {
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
          romanizeLinesFn: (texts, lang, {cancel}) async => const [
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
        );

        final result = await romanizer.read(const ['보고'], ReadingLang.ko);
        expect(result['보고']?.text, 'bogo');
        expect(result['보고']?.segments, isEmpty);
      },
    );

    test('skips bridge call when token is already cancelled', () async {
      var calls = 0;
      final romanizer = RomanizerNative(
        romanizeLinesFn: (texts, lang, {cancel}) async {
          calls++;
          return const [];
        },
      );

      final cancel = CancelToken()..cancel();
      final result = await romanizer.read(
        const ['사랑해'],
        ReadingLang.ko,
        cancel: cancel,
      );

      expect(result, isEmpty);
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
        expect(result, isEmpty);
      },
    );

    test('drops results if cancelled while bridge call is in flight', () async {
      final completer = Completer<List<LineReadingDto?>>();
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
      completer.complete(const [
        LineReadingDto(ruby: [], text: 'saranghae', segments: []),
      ]);

      expect(await future, isEmpty);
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
