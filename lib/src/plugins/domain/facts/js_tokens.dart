/// What a [JsToken] is.
enum JsTokenKind {
  /// `// …` or `/* … */`; the text is without the marks.
  comment,

  /// A quoted string, or one text part of a template; escapes are decoded.
  string,

  /// A regular expression with its slashes and flags, as written.
  regex,

  /// An identifier or keyword; `\u` escapes are decoded.
  name,

  /// A number, as written.
  number,

  /// One punctuation character, or `++` / `--`.
  mark,
}

/// A piece of a script; [line] counts from 1.
typedef JsToken = ({JsTokenKind kind, String text, int line});

/// Splits [source] into tokens, enough to tell code, text and comments apart.
/// It never fails: text that is not valid JavaScript still gives tokens, and
/// an unclosed string, template or comment ends with its line or the file.
///
/// shortcut: a `/` after `}` is read as the start of a regex when one closes on
/// the same line, which only a real parser can tell from a division; use one
/// if the facts ever have to be complete.
List<JsToken> jsTokens(String source) => _Scanner(source).run();

final _nameStart = RegExp(r'[\p{ID_Start}$_#\\]', unicode: true);
final _namePart = RegExp(
  r'(?:[\p{ID_Continue}$\u200c\u200d]|\\u[0-9a-fA-F]{4}|\\u\{[0-9a-fA-F]+\})+',
  unicode: true,
);
final _number = RegExp(r'\.?\d(?:[eE][+-]|[\w.])*');
final _blank = RegExp(r'\s');
final _lineEnd = RegExp('[\n\r\u2028\u2029]');
final _escape = RegExp(
  r'\\(?:u\{([0-9a-fA-F]+)\}|u([0-9a-fA-F]{4})|x([0-9a-fA-F]{2})|'
  r'([0-7]{1,3})|(\r\n|[^]))',
);

/// Bounded, so a long line of lone slashes does not cost its length squared.
final _regex = RegExp(
  r'/(?![*/])(?:\\[^\n\r]|\[(?:\\[^\n\r]|[^\]\\\n\r]){0,1000}\]|'
  r'[^/\\\[\n\r]){1,1000}/\w*',
);

/// Words after which a `/` starts a regex, not a division.
const _beforeValue = {
  'await',
  'case',
  'delete',
  'do',
  'else',
  'in',
  'instanceof',
  'new',
  'of',
  'return',
  'throw',
  'typeof',
  'void',
  'yield',
};

/// Words whose `( … )` is followed by a statement, so a `/` is a regex there.
const _beforeCondition = {'if', 'while', 'for', 'with'};

String _unescape(String text) => !text.contains(r'\')
    ? text
    : text.replaceAllMapped(_escape, (m) {
        final hex = m[1] ?? m[2] ?? m[3];
        if (hex != null) {
          final code = int.tryParse(hex, radix: 16) ?? -1;
          return code < 0 || code > 0x10ffff ? '' : String.fromCharCode(code);
        }
        if (m[4] case final octal?) {
          return String.fromCharCode(int.parse(octal, radix: 8));
        }
        return switch (m[5]!) {
          'n' => '\n',
          'r' => '\r',
          't' => '\t',
          'b' => '\b',
          'f' => '\f',
          'v' => '\v',
          // A line continuation.
          '\n' || '\r' || '\r\n' || '\u2028' || '\u2029' => '',
          final other => other,
        };
      });

class _Scanner {
  _Scanner(this.source);

  final String source;
  final _tokens = <JsToken>[];
  var _at = 0;
  var _line = 1;

  /// Whether a `/` here starts a regex.
  var _valueNext = true;

  /// For each open `(`: whether it belongs to an `if`, `while`, `for`, `with`.
  final _parens = <bool>[];

  /// For each open `{`: whether it is the `${` of a template.
  final _braces = <bool>[];

  List<JsToken> run() {
    while (_at < source.length) {
      final char = source[_at];
      if (_blank.hasMatch(char)) {
        _skip(_at + 1);
      } else if (source.startsWith('//', _at)) {
        final end = source.indexOf(_lineEnd, _at);
        _comment(end < 0 ? source.length : end, 0);
      } else if (source.startsWith('/*', _at)) {
        final end = source.indexOf('*/', _at + 2);
        _comment(end < 0 ? source.length : end + 2, end < 0 ? 0 : 2);
      } else if (char == '"' || char == "'") {
        _string(char);
      } else if (char == '`') {
        _template();
      } else if (_number.matchAsPrefix(source, _at) case final match?) {
        _add(JsTokenKind.number, match[0]!, match.end, valueNext: false);
      } else if (_nameStart.matchAsPrefix(source, _at) != null) {
        _name();
      } else {
        _mark(char);
      }
    }
    return _tokens;
  }

  /// Moves to [end], counting the lines passed.
  void _skip(int end) {
    for (; _at < end; _at++) {
      final unit = source.codeUnitAt(_at);
      if (unit == 0x0a ||
          unit == 0x2028 ||
          unit == 0x2029 ||
          (unit == 0x0d && !source.startsWith('\n', _at + 1))) {
        _line++;
      }
    }
  }

  void _add(JsTokenKind kind, String text, int end, {required bool valueNext}) {
    _tokens.add((kind: kind, text: text, line: _line));
    _valueNext = valueNext;
    _skip(end);
  }

  void _comment(int end, int mark) => _add(
    JsTokenKind.comment,
    source.substring(_at + 2, end - mark),
    end,
    valueNext: _valueNext,
  );

  void _string(String quote) {
    var end = _at + 1;
    while (end < source.length && source[end] != quote) {
      if (source[end] == '\n' || source[end] == '\r') break;
      if (source[end] == r'\') {
        end += source.startsWith('\r\n', end + 1) ? 2 : 1;
      }
      end++;
    }
    if (end > source.length) end = source.length;
    final closed = end < source.length && source[end] == quote;
    _add(
      JsTokenKind.string,
      _unescape(source.substring(_at + 1, end)),
      closed ? end + 1 : end,
      valueNext: false,
    );
  }

  /// Reads a template part from its opening mark (a backtick, or the `}` that
  /// closes a `${`) to the next `${` or the closing backtick.
  void _template() {
    var end = _at + 1;
    while (end < source.length &&
        source[end] != '`' &&
        !source.startsWith(r'${', end)) {
      end += source[end] == r'\' ? 2 : 1;
    }
    if (end > source.length) end = source.length;
    final opens = source.startsWith(r'${', end);
    if (opens) _braces.add(true);
    _add(
      JsTokenKind.string,
      _unescape(source.substring(_at + 1, end)),
      opens
          ? end + 2
          : end == source.length
          ? end
          : end + 1,
      valueNext: opens,
    );
  }

  void _name() {
    // `#private` and a stray `\` start with a character the pattern leaves out.
    final match = _namePart.matchAsPrefix(source, _at);
    if (match == null) return _mark(source[_at]);
    final text = _unescape(match[0]!);
    final member = _tokens.isNotEmpty && _tokens.last.text == '.';
    _add(
      JsTokenKind.name,
      text,
      match.end,
      valueNext: !member && _beforeValue.contains(text),
    );
  }

  void _mark(String char) {
    if (char == '/' && _valueNext) {
      if (_regex.matchAsPrefix(source, _at) case final match?) {
        return _add(JsTokenKind.regex, match[0]!, match.end, valueNext: false);
      }
    }
    if ((char == '+' || char == '-') && source.startsWith(char, _at + 1)) {
      // `i++ / 2` divides; `++` keeps what came before it.
      return _add(
        JsTokenKind.mark,
        '$char$char',
        _at + 2,
        valueNext: _valueNext,
      );
    }
    var valueNext = char != ']';
    switch (char) {
      case '(':
        _parens.add(
          _tokens.isNotEmpty && _beforeCondition.contains(_tokens.last.text),
        );
      case ')':
        valueNext = _parens.isNotEmpty && _parens.removeLast();
      case '{':
        _braces.add(false);
      case '}':
        if (_braces.isNotEmpty && _braces.removeLast()) return _template();
    }
    _add(JsTokenKind.mark, char, _at + 1, valueNext: valueNext);
  }
}
