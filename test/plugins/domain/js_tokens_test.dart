import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/plugins/domain/facts/js_tokens.dart';

List<String> _texts(String source, JsTokenKind kind) => [
  for (final token in jsTokens(source).tokens)
    if (token.kind == kind) token.text,
];

List<String> _strings(String source) => _texts(source, JsTokenKind.string);
List<String> _comments(String source) => _texts(source, JsTokenKind.comment);
List<String> _regexes(String source) => _texts(source, JsTokenKind.regex);

void main() {
  test('comment marks inside a string do not start a comment', () {
    const source = """
var accept = 'text/html,*/*;q=0.8'; var host = 'https://j-lyric.net';
var other = "q=0.9,*/*"; // real
""";
    expect(_strings(source), [
      'text/html,*/*;q=0.8',
      'https://j-lyric.net',
      'q=0.9,*/*',
    ]);
    expect(_comments(source), [' real']);
  });

  test('quotes inside a comment or a regex do not start a string', () {
    const source = """
// it's
/* "a" */ var r = /["'`]/g; x.replace(/\\/"/, 'b'); if (x) /'/.test(y);
""";
    expect(_strings(source), ['b']);
    expect(_comments(source), [" it's", ' "a" ']);
    expect(_regexes(source), ["/[\"'`]/g", r'/\/"/', "/'/"]);
  });

  test('a division is not a regex', () {
    const source = "a = b / 2 + 'x' / c; (a) / 2 + 'y' / 1; i++ / 2 + 'z' / 1;";
    expect(_regexes(source), isEmpty);
    expect(_strings(source), ['x', 'y', 'z']);
  });

  test('a member named like a keyword is a name', () {
    const source = "a.return / 2 + 'x' / 1; a.if(b) / 2 + 'y' / 1;";
    expect(_regexes(source), isEmpty);
    expect(_strings(source), ['x', 'y']);
  });

  test('tokens cover the source they came from', () {
    const source = r"/* a */ f(`b${c}`, 'd')";
    expect(
      [
        for (final t in jsTokens(source).tokens)
          source.substring(t.start, t.end),
      ],
      ['/* a */', 'f', '(', r'`b${', 'c', '}`', ',', "'d'", ')'],
    );
  });

  group('the split is sure', () {
    for (final code in [
      "a = b / 2; (c) / 2; if (x) /'/.test(y); d[0] / 2; 1..in / 2;",
      r"x.replace(/a/g, 'b'); y = `a${ {k: 1}.k / 2 }b` / 2; s = '<!-- -->';",
      'function f() {}\nvar r = /a/; a.of / 2; a?.in / 2; while (n --> 0);',
      'f(...a.b / 2); [...typeof /a/]; x = y => /a/; 0xe+/a/; 1e+5 / 2;',
      'class A extends /a/.constructor { #in = 1; b() { this.#in / 2; } }',
      '017.in / 2; 017. in / 2; 017 /**/.in / 2; 08.5 / 2; 0.5.in / 2;',
      'x.for\nawait (4) / 2; this.#for\nawait (4) / 2; for await (x of y) /a/;',
      'if/**/(1) /a/; /*if*/(4) / 2; "if"(4) / 2; for await (x of y) /a/;',
    ]) {
      test(code, () => expect(jsTokens(code).sure, isTrue));
    }
  });

  group('a guess makes the split unsure', () {
    for (final code in [
      'x = {} / 1;',
      '{} /a/.test(b);',
      'of / 2 / 3',
      'of++ / 1',
      'break\n/a/',
      'var x\n/a/;',
      'a\n++/a/.lastIndex',
      'a <!-- b',
      '--> b',
      '#!/usr/bin/env node',
      '1in / 1',
      '\u2603 / 1',
      "'open",
      '`open',
      '/* open',
      'f(',
      'f)',
      '}',
    ]) {
      test(code, () => expect(jsTokens(code).sure, isFalse));
    }
  });

  test('octal escapes end where the language ends them', () {
    expect(_strings(r"'\57a\577b\0'"), ['/a/7b\u0000']);
  });

  // Each of these took 17 s or more when every `/` could read on to the end of
  // the line; now well under a second.
  for (final piece in ['[/]', '/[', '[${',' * 999}/]', '/=']) {
    test('a long line of ${piece.substring(0, 2)} is read in time', () {
      final watch = Stopwatch()..start();
      jsTokens(piece * ((1 << 20) ~/ piece.length));
      expect(watch.elapsed, lessThan(const Duration(seconds: 8)));
    });
  }

  test('a template gives its text parts and the code between them', () {
    const source = r"f(`https://a.com/${ {k: `in${b}`}.k + 'c' }/d`) // e";
    expect(_strings(source), ['https://a.com/', 'in', '', 'c', '/d']);
    expect(_comments(source), [' e']);
  });

  test('escapes are decoded in strings and names', () {
    expect(_strings(r"'\x68ttp\u0073:\/\/\u{61}.com\n'"), ['https://a.com\n']);
    expect(_strings("'a\\\nb'"), ['ab']);
    expect(_texts(r'f\u0065tch(1)', JsTokenKind.name), ['fetch']);
  });

  test('lines are counted over every line ending', () {
    final (:tokens, sure: _) = jsTokens('a\r\n/* b\n c */ d\re\u2028`\n`f');
    expect([for (final t in tokens) t.line], [1, 2, 3, 4, 5, 6]);
  });

  test('broken code still ends', () {
    const pieces = [
      "'", '"', '`', r'`${', '/*', '//', '/', '/[', r'\', r"'\", r'`\', '}', //
      ')', '#', '\ud800', r'\u{ffffffffffff}', r"'\u{ffffffffffffffffffff}'",
    ];
    for (final a in pieces) {
      for (final b in pieces) {
        for (final join in ['', ' ', '\n']) {
          expect(() => jsTokens('$a$join$b'), returnsNormally);
        }
      }
    }
  });
}
