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

  /// One punctuation character, or `++`, `--`, `...`.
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
/// One wrong guess can turn the code after it into a "comment", so
/// [JsReading.sure] holds only while every `/` stands where one reading is
/// possible ([_Scanner._slash]); never trust the tokens alone without it.
JsReading jsTokens(String source) => _Scanner(source).run();

final _nameStart = RegExp(r'[\p{ID_Start}$_#\\]', unicode: true);
final _namePart = RegExp(
  r'(?:[\p{ID_Continue}$\u200c\u200d]|\\u[0-9a-fA-F]{4}|\\u\{[0-9a-fA-F]+\})+',
  unicode: true,
);
final _number = RegExp(
  // An old octal number (`017`) takes no dot: `017. in` is a member.
  r'0[xXoObB]\w*|0[0-7]+(?![\d_])|(?:\d[\d_]*\.?[\d_]*|\.\d[\d_]*)(?:[eE][+-]?\d[\d_]*)?n?',
);
final _word = RegExp(r'\w*');
final _blank = RegExp(r'\s');
final _lineEnd = RegExp('[\n\r\u2028\u2029]');
final _escape = RegExp(
  r'\\(?:u\{([0-9a-fA-F]+)\}|u([0-9a-fA-F]{4})|x([0-9a-fA-F]{2})|'
  r'([0-3][0-7]{0,2}|[4-7][0-7]?)|(\r\n|[^]))',
);

/// Words after which a `/` starts a regex; none can be a variable.
const _beforeValue = {
  'case',
  'delete',
  'do',
  'else',
  'extends',
  'in',
  'instanceof',
  'new',
  'return',
  'throw',
  'typeof',
  'void',
};

/// Words that may be a variable, or end a statement on their own.
const _unclear = {'await', 'break', 'continue', 'debugger', 'of', 'yield'};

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

/// Whether the name after [token] is a member: `a.b`, `a?.b` or `#b`.
bool isJsMemberMark(JsToken? token) =>
    isJsMark(token, '.') || isJsMark(token, '#');

/// Whether [token] is the mark [text], not a string or comment that reads so.
bool isJsMark(JsToken? token, String text) =>
    token != null && token.kind == JsTokenKind.mark && token.text == text;

class _Scanner {
  _Scanner(this.source);

  final String source;
  final _tokens = <JsToken>[];
  var _at = 0;
  var _line = 1;

  /// The last token that is no comment, the one before it, and the line the
  /// last one ends on.
  JsToken? _last;
  JsToken? _secondLast;
  var _lastLine = 1;

  /// Whether [_secondLast] names a member.
  var _secondIsMember = false;

  /// Whether [_last] closes the `( … )` of an `if`, `while`, `for` or `with`.
  var _condition = false;

  /// How many characters may still be read for a `/` that turns out to start no
  /// regex. Without a limit, a long line of them costs its length squared.
  late var _regexBudget = 1000 + 8 * source.length;

  var _sure = true;

  /// For each open `(`: whether it belongs to an `if`, `while`, `for`, `with`.
  final _parens = <bool>[];

  /// For each open `{`: whether it is the `${` of a template.
  final _braces = <bool>[];

  JsReading run() {
    // A comment in a classic script, like `<!--` and `-->` in [_mark]. Plugins
    // have none: they only count as a reason not to trust the split.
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
        // No number runs into a name: it was read wrong.
        if (_nameStart.matchAsPrefix(source, match.end) != null) _sure = false;
        _add(JsTokenKind.number, match[0]!, match.end);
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

  void _add(JsTokenKind kind, String text, int end) {
    final token = (kind: kind, text: text, line: _line, start: _at, end: end);
    _tokens.add(token);
    _skip(end);
    if (kind == JsTokenKind.comment) return;
    _secondIsMember = _isMember;
    _secondLast = _last;
    _last = token;
    _lastLine = _line;
    _condition = false;
  }

  void _comment(int end, int mark) =>
      _add(JsTokenKind.comment, source.substring(_at + 2, end - mark), end);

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
    );
  }

  void _name() {
    // `#private` and a stray `\` start with a character the pattern leaves out.
    final match = _namePart.matchAsPrefix(source, _at);
    if (match == null) return _mark(source[_at]);
    _add(JsTokenKind.name, unescapeJs(match[0]!), match.end);
  }

  /// Whether [_last] names a member (`a.if`, `#if`), not a word of its own.
  bool get _isMember => isJsMemberMark(_secondLast);

  /// What a `/` here is: true for the start of a regex, false for a division,
  /// null when it could be either.
  bool? _slash() {
    final last = _last;
    if (last == null) return true;
    // A line end may end the statement: `var x` and then a regex.
    final divides = _line == _lastLine ? false : null;
    switch (last.kind) {
      case JsTokenKind.number || JsTokenKind.regex:
        return divides;
      case JsTokenKind.string:
        // The `${` of a template, or a closed string.
        return source[last.end - 1] == '{' ? true : divides;
      case JsTokenKind.name:
        if (_isMember) return divides;
        if (_beforeValue.contains(last.text)) return true;
        return _unclear.contains(last.text) ? null : divides;
      case JsTokenKind.mark:
        return switch (last.text) {
          ')' => _condition && _line == _lastLine ? true : divides,
          ']' => divides,
          '}' || '++' || '--' => null,
          _ => true,
        };
      case JsTokenKind.comment:
        return null;
    }
  }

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
    // A letter newer than the tables of Dart, or nothing JavaScript has.
    if (char.codeUnitAt(0) > 0x7f || char == '@' || char == r'\') _sure = false;
    if (source.startsWith('<!--', _at) ||
        (source.startsWith('-->', _at) &&
            (_last == null || _line != _lastLine))) {
      _sure = false;
    }
    if (char == '/') {
      final regex = _slash();
      if (regex == null) _sure = false;
      // `i++ / 2` is the usual one of the two after a `++`.
      if (regex ?? !(isJsMark(_last, '++') || isJsMark(_last, '--'))) {
        if (_regexEnd() case final end?) {
          return _add(JsTokenKind.regex, source.substring(_at, end), end);
        }
      }
    }
    if (source.startsWith('...', _at)) {
      return _add(JsTokenKind.mark, '...', _at + 3);
    }
    if ((char == '+' || char == '-') && source.startsWith(char, _at + 1)) {
      return _add(JsTokenKind.mark, '$char$char', _at + 2);
    }
    var condition = false;
    switch (char) {
      case '(':
        final last = _last;
        _parens.add(
          last != null &&
              last.kind == JsTokenKind.name &&
              (_beforeCondition.contains(last.text) && !_isMember ||
                  last.text == 'await' &&
                      _secondLast?.kind == JsTokenKind.name &&
                      _secondLast?.text == 'for' &&
                      !_secondIsMember),
        );
      case ')':
        if (_parens.isEmpty) _sure = false;
        condition = _parens.isNotEmpty && _parens.removeLast();
      case '{':
        _braces.add(false);
      case '}':
        if (_braces.isEmpty) _sure = false;
        if (_braces.isNotEmpty && _braces.removeLast()) return _template();
    }
    _add(JsTokenKind.mark, char, _at + 1);
    _condition = condition;
  }
}
