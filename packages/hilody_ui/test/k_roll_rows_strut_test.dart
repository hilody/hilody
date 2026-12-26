import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'support/nunito.dart';

const _jp = 'NotoSansJPTest';
const _text = '君の名前を呼ぶ声が聞こえる夜空の下で Oh my love 世界の遠く';
const _plain = '君の名前を呼ぶ Oh my love 聞こえる夜空の下で Say my name';

Future<void> _load(String family, String path) async {
  final bytes = File(path).readAsBytesSync();
  await (FontLoader(
    family,
  )..addFont(Future.value(ByteData.sublistView(bytes)))).load();
}

KRubySpan _ruby(String word, String reading) {
  final start = _text.indexOf(word);
  return KRubySpan(start: start, end: start + word.length, text: reading);
}

void main() {
  setUpAll(() async {
    await loadBundledNunito();
    await _load(_jp, 'test/fonts/NotoSansJP-subset.otf');
    await _load('Inter', '../../assets/fonts/Inter-Bold.ttf');
  });

  for (final family in ['Nunito', 'Inter']) {
    for (final (size, up) in [(22.0, 1.0), (17.6, 1.25)]) {
      for (final scale in [0.50, 0.60]) {
        testWidgets('$family $size reading $scale', (tester) async {
          final rubySize = size * scale * up * KRubyText.rubySizeRatio;
          final row = kRollRowHeight(size, ruby: rubySize);
          final style = TextStyle(
            fontFamily: family,
            fontFamilyFallback: const [_jp],
            fontSize: size,
            height: 1,
            fontWeight: FontWeight.w700,
          );
          final spans = [
            _ruby('君', 'きみ'),
            _ruby('名前', 'なまえ'),
            _ruby('夜空', 'よぞら'),
            _ruby('世界', 'せかい'),
          ];
          final report = StringBuffer('row $row');
          final problems = <String>[];
          for (final (text, marks) in [
            (_text, spans),
            (_plain, const <KRubySpan>[]),
          ]) {
            final widget = KRubyText(
              text,
              spans: marks,
              readingScale: scale * up,
              style: style,
              strutStyle: kRollStrut(style, row, TextScaler.noScaling),
            );
            await tester.pumpWidget(
              MaterialApp(
                home: Align(
                  alignment: Alignment.topLeft,
                  child: SizedBox(width: size * 9, child: widget),
                ),
              ),
            );
            final paragraph = tester.renderObject<RenderParagraph>(
              find
                  .descendant(
                    of: find.byType(KRubyText),
                    matching: find.byType(RichText),
                  )
                  .first,
            );
            final painter = widget.painter(
              tester.element(find.byType(KRubyText)),
              maxWidth: size * 9,
            );
            final lines = painter.computeLineMetrics();
            painter.dispose();
            report.write(
              ' | ${lines.length} rows, total ${paragraph.size.height}, '
              'baselines '
              '${[for (final l in lines) l.baseline.toStringAsFixed(2)]}',
            );
            if (lines.length < 3) problems.add('fewer than three rows');
            if ((paragraph.size.height - lines.length * row).abs() > 0.01) {
              problems.add('total height');
            }
            for (var i = 1; i < lines.length; i++) {
              if ((lines[i].baseline - lines[i - 1].baseline - row).abs() >
                  0.01) {
                problems.add('uneven row $i');
              }
            }
            final top = tester.getTopLeft(find.byType(KRubyText)).dy;
            for (final span in marks) {
              final above = tester.getRect(find.text(span.text));
              final below = tester.getRect(
                find.text(text.substring(span.start, span.end)),
              );
              final line = ((below.center.dy - top) / row).floor();
              final over = line * row - (above.top - top);
              final under = below.bottom - top - (line + 1) * row;
              report.write(
                ' | ${span.text} line $line '
                'over ${over.toStringAsFixed(2)} '
                'under ${under.toStringAsFixed(2)}',
              );
              if (over > 0.01) problems.add('${span.text} above its row');
            }
          }
          expect(problems, isEmpty, reason: report.toString());
        });
      }
    }
  }

  testWidgets('a run taller than its row does not push the rows apart', (
    tester,
  ) async {
    const style = TextStyle(fontFamily: 'Nunito', fontSize: 22, height: 1);
    final row = kRollRowHeight(22);
    await tester.pumpWidget(
      MaterialApp(
        home: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 200,
            child: Text.rich(
              const TextSpan(
                style: style,
                children: [
                  TextSpan(text: 'Shape of you and the '),
                  // As tall as a fallback face with a high ascent.
                  TextSpan(text: 'BIG ', style: TextStyle(fontSize: 44)),
                  TextSpan(text: 'words that follow it on more rows'),
                ],
              ),
              strutStyle: kRollStrut(style, row, TextScaler.noScaling),
            ),
          ),
        ),
      ),
    );
    final height = tester.getSize(find.byType(RichText)).height;
    expect(height, greaterThan(2 * row));
    expect(height % row, 0);
  });
}
