import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/plugins/domain/facts/js_tokens.dart';

List<String> _texts(String source, JsTokenKind kind) => [
  for (final token in jsTokens(source))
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
    final tokens = jsTokens('a\r\n/* b\n c */ d\re\u2028`\n`f');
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
