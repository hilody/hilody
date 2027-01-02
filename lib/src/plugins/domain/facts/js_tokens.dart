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

/// A piece of a script: [line] counts from 1, and it covers the source from
/// [start] to [end] with its quotes or marks (`${` included).
typedef JsToken = ({
  JsTokenKind kind,
  String text,
  int line,
  int start,
  int end,
});

/// [sure] is false when the split may be wrong somewhere, so that what looks
/// like a comment or a string may be code that runs.
typedef JsReading = ({List<JsToken> tokens, bool sure});

/// Splits [source] into tokens, enough to tell code, text and comments apart.
/// It never fails: text that is not valid JavaScript still gives tokens, and
/// an unclosed string, template or comment ends with its line or the file.
///
/// Only a real parser always knows whether a `/` divides or starts a regex.
/// One wrong guess can turn the code after it into a "comment", so every guess
/// clears [JsReading.sure]: never trust the tokens alone then.
JsReading jsTokens(String source) => _Scanner(source).run();

final _nameStart = RegExp(r'[\p{ID_Start}$_#\\]', unicode: true);
final _namePart = RegExp(
  r'(?:[\p{ID_Continue}$\u200c\u200d]|\\u[0-9a-fA-F]{4}|\\u\{[0-9a-fA-F]+\})+',
  unicode: true,
);
final _number = RegExp(r'\.?\d(?:[eE][+-]|[\w.])*');
final _word = RegExp(r'\w*');
final _blank = RegExp(r'\s');
final _lineEnd = RegExp('[\n\r\u2028\u2029]');
final _escape = RegExp(
  r'\\(?:u\{([0-9a-fA-F]+)\}|u([0-9a-fA-F]{4})|x([0-9a-fA-F]{2})|'
  r'([0-7]{1,3})|(\r\n|[^]))',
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

/// Those of [_beforeValue] a script may also use as a variable.
const _maybeVariable = {'await', 'of', 'yield'};

/// Words whose `( … )` is followed by a statement, so a `/` is a regex there.
const _beforeCondition = {'if', 'while', 'for', 'with'};

/// [text] with the escapes of a string or a name decoded.
String unescapeJs(String text) => !text.contains(r'\')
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

  /// How many characters may still be read for a `/` that turns out to start no
  /// regex. Without a limit, a long line of them costs its length squared.
  late var _regexBudget = 1000 + 8 * source.length;

  var _sure = true;

  /// Whether [_valueNext] is a guess: after a `}`, which ends a block or an
  /// object, or a word of [_maybeVariable].
  var _guessed = false;

  /// For each open `(`: whether it belongs to an `if`, `while`, `for`, `with`.
  final _parens = <bool>[];

  /// For each open `{`: whether it is the `${` of a template.
  final _braces = <bool>[];

  JsReading run() {
    // A comment in a classic script, like `<!--` and `-->` in [_mark]. Honest
    // plugins have none: they only count as a reason not to trust the split.
    if (source.startsWith('#!')) _sure = false;
    while (_at < source.length) {
      final char = source[_at];
      if (_blank.hasMatch(char)) {
        _skip(_at + 1);
      } else if (source.startsWith('//', _at)) {
        final end = source.indexOf(_lineEnd, _at);
        _comment(end < 0 ? source.length : end, 0);
      } else if (source.startsWith('/*', _at)) {
        final end = source.indexOf('*/', _at + 2);
        if (end < 0) _sure = false;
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
    if (_braces.isNotEmpty || _parens.isNotEmpty) _sure = false;
    return (tokens: _tokens, sure: _sure);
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
    _tokens.add((kind: kind, text: text, line: _line, start: _at, end: end));
    _valueNext = valueNext;
    if (kind != JsTokenKind.comment) _guessed = false;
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
    if (!closed) _sure = false;
    _add(
      JsTokenKind.string,
      unescapeJs(source.substring(_at + 1, end)),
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
    if (end == source.length) _sure = false;
    if (opens) _braces.add(true);
    _add(
      JsTokenKind.string,
      unescapeJs(source.substring(_at + 1, end)),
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
    final text = unescapeJs(match[0]!);
    _add(
      JsTokenKind.name,
      text,
      match.end,
      valueNext: !_afterDot(_tokens.length) && _beforeValue.contains(text),
    );
    _guessed = _valueNext && _maybeVariable.contains(text);
  }

  /// Whether the token at [i] names a member (`a.if`), not a word of its own.
  bool _afterDot(int i) => i > 0 && _tokens[i - 1].text == '.';

  /// The end of the regex that starts here, or null when the line has none.
  int? _regexEnd() {
    var inClass = false;
    var end = _at + 1;
    for (; end < source.length && _regexBudget > 0; end++) {
      final char = source[end];
      if (char == '\n' || char == '\r') break;
      if (char == r'\') {
        end++;
      } else if (char == '[') {
        inClass = true;
      } else if (char == ']') {
        inClass = false;
      } else if (char == '/' && !inClass) {
        return _word.matchAsPrefix(source, end + 1)!.end;
      }
    }
    _regexBudget -= end - _at;
    _sure = false;
    return null;
  }

  void _mark(String char) {
    if (source.startsWith('<!--', _at) || source.startsWith('-->', _at)) {
      _sure = false;
    }
    if (char == '/' && _valueNext) {
      if (_guessed) _sure = false;
      if (_regexEnd() case final end?) {
        final text = source.substring(_at, end);
        return _add(JsTokenKind.regex, text, end, valueNext: false);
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
          _tokens.isNotEmpty &&
              _beforeCondition.contains(_tokens.last.text) &&
              !_afterDot(_tokens.length - 1),
        );
      case ')':
        valueNext = _parens.isNotEmpty && _parens.removeLast();
      case '{':
        _braces.add(false);
      case '}':
        if (_braces.isNotEmpty && _braces.removeLast()) return _template();
    }
    _add(JsTokenKind.mark, char, _at + 1, valueNext: valueNext);
    _guessed = char == '}';
  }
}
