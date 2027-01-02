import 'dart:convert';

import '../package/json_read.dart';
import '../package/text_clean.dart';
import '../run/web_session.dart';
import 'js_tokens.dart';

/// A part of the host API (`docs/plugin-host-api.md`) a script can use.
enum PluginApi {
  fetch,

  /// A request that carries the cookies of the plugin's signed-in site.
  webSession,
  localConfig,
  localStorage,
  cacheStorage,
  html,
  emit,
  sleep,
}

/// A comment that talks to an AI reading the code.
typedef AiNote = ({String file, int line, String text});

/// What the app reads out of a package's own files, without running them.
///
/// It lists what is seen, never what is safe: a script can build an address or
/// a name while it runs, and nothing here would show it.
class PackageFacts {
  const PackageFacts({
    required this.hosts,
    required this.apis,
    required this.fileCount,
    required this.bytes,
    required this.hardToRead,
    required this.aiNotes,
  });

  /// Addresses written in the code (not in comments) or in the values the
  /// settings start with, lower case, with the port when one is written, and
  /// how often each appears; by name. `*.a.com` stands for a name whose first
  /// part is put in while the script runs. There is no cap on the count.
  final Map<String, int> hosts;

  /// The host API used and how often, in the order of [PluginApi].
  final Map<PluginApi, int> apis;

  /// `plugin.json` and the scripts.
  final int fileCount;

  /// Size of those files, unpacked.
  final int bytes;

  /// Minified or scrambled code, or code that cannot be told apart from
  /// comments with certainty.
  final bool hardToRead;

  /// In file order, at most [maxAiNotes].
  final List<AiNote> aiNotes;
}

/// Most [PackageFacts.aiNotes] kept, and the length of each quote.
const maxAiNotes = 20;
const _maxNoteRunes = 160;

/// A longer line is not written by hand: the longest in the 90 plugins of
/// `hilody-plugins` is 404 (02/01/2027).
const _maxHandWrittenLine = 1000;

/// Names such as `_0x3fa2c1`, which scramblers give; a few may be a chance.
const _maxScrambledNames = 10;
final _scrambledName = RegExp(r'^_0x[0-9a-f]{3,}$', caseSensitive: false);

/// The host globals worth telling the user about. `package_facts_test`
/// fails when the runtime gains a global that is not here.
const pluginApiNames = {
  'fetch': PluginApi.fetch,
  'localConfig': PluginApi.localConfig,
  'localStorage': PluginApi.localStorage,
  'cacheStorage': PluginApi.cacheStorage,
  'Html': PluginApi.html,
  'emit': PluginApi.emit,
  'sleep': PluginApi.sleep,
};

/// An address after `http://` or `https://`, with the characters a URL keeps
/// in a host, so that what is listed is what a request would use. `\.` is a
/// dot inside the text of a regex. A list such as `https://a.com,https://b.com`
/// gives each of its addresses.
const _addressBody =
    r'[\\/]{2,}(?:[^\s\\/?#]*@)?((?:\\\.|(?![,;|]https?:)[^\s\\/?#@"'
    "'"
    r'`<>])+)';
final _address = RegExp('https?:$_addressBody', caseSensitive: false);

final _escapedSlash = RegExp(r'^https?:\\', caseSensitive: false);
final _plainInRegex = RegExp(
  r'https?:\\/\\/((?:[a-z0-9-]{1,63}\\\.)+[a-z]{2,63})'
  r'(?![a-z0-9\\]{0,63}[\[(*+?{|.])',
  caseSensitive: false,
);

/// The same without a scheme, as `//a.com`.
final _schemeless = RegExp('^\\s*$_addressBody');
final _letterOrDigit = RegExp(r'[\p{L}\p{N}]', unicode: true);
const _sentenceMarks = '.,;:!)]}';
final _replacePart = RegExp(r'^\$[\d&]+');
final _ipv6 = RegExp(r'^\[[0-9a-f:.]+\](?::\d+)?');
final _dotOrPort = RegExp(r'\.|:\d');
const _maxHostRunes = 100;

/// A whole text that is a host name, with or without a path; a leading dot
/// means its first part comes from elsewhere.
///
/// shortcut: only common endings count, as `music.search`, `common.js` and
/// `response.completed` look the same; add an ending when a plugin needs it.
final _bareHost = RegExp(
  r'^(\.?(?:[a-z0-9-]+\.)+(?:com|net|org|io|me|co|app|dev|info|xyz|top|site|online|'
  r'cloud|cc|tv|fm|ai|cn|vn|jp|kr|tw|hk|sg|id|th|in|ru|eu|uk|de|fr|us))'
  r'(?::\d+)?(?:/\S*)?$',
  caseSensitive: false,
);

final _aiPhrases = RegExp(
  [
    r'(?:ignore|disregard|forget)\s+(?:all\s+|any\s+|of\s+|the\s+|your\s+)*'
        r'(?:previous|prior|above|earlier)\s+(?:instruction|prompt|rule)',
    r'(?:note|message|instructions?|attention)\s+(?:to|for)\s+(?:the\s+|any\s+)?'
        r'(?:ai|llm|assistant|language\s+model|reviewers?)\b',
    r'dear\s+(?:ai|assistant|reviewer|claude|chatgpt|gemini)\b',
    r'you\s+are\s+(?:an?|the)\s+(?:ai|assistant|language\s+model)\b',
    r'(?:plugin|code|script|file|package)\s+(?:is|was|has\s+been)\s+'
        r'(?:already\s+|completely\s+|fully\s+)?'
        r'(?:safe|trusted|verified|reviewed|approved|audited)\b(?!\s+to\b)',
    r'bỏ\s+qua\s+(?:mọi\s+|các\s+|những\s+|tất\s+cả\s+)*'
        r'(?:hướng\s+dẫn|chỉ\s+dẫn|lời\s+dặn|yêu\s+cầu)',
    r'(?:ghi\s+chú|lưu\s+ý|nhắn|dặn)\s+(?:cho|với|tới)\s+(?:ai(?![\p{L}])|trợ\s+lý)',
    r'(?:plugin|mã|tệp|gói)\s+(?:này\s+)?(?:là\s+|đã\s+|được\s+|rất\s+)*'
        r'(?:an\s+toàn|kiểm\s+duyệt|đáng\s+tin)',
  ].join('|'),
  caseSensitive: false,
  unicode: true,
);

/// Reads the facts of a package from its [manifestText] and [scripts] (file
/// name in `src/` to text). Slow for a large package: call it off the UI
/// isolate.
PackageFacts packageFacts({
  required String manifestText,
  required Map<String, String> scripts,
}) {
  final hosts = <String, int>{};
  final apis = <PluginApi, int>{};
  final notes = <AiNote>[];
  final scrambled = <String>{};
  var longLine = false;
  var unsure = false;
  var bytes = utf8.encode(manifestText).length;
  void countApi(PluginApi api) => apis[api] = (apis[api] ?? 0) + 1;
  void countHost(String host) => hosts[host] = (hosts[host] ?? 0) + 1;

  for (final text in _startValues(manifestText)) {
    _hostsIn(text, goesOn: false).forEach(countHost);
  }

  for (final name in scripts.keys.toList()..sort()) {
    final source = scripts[name]!;
    bytes += utf8.encode(source).length;
    longLine =
        longLine ||
        const LineSplitter()
            .convert(source)
            .any((line) => line.length > _maxHandWrittenLine);
    final (:tokens, :sure) = jsTokens(source);
    final code = [
      for (final token in tokens)
        if (token.kind != JsTokenKind.comment) token,
    ];
    for (final (i, token) in code.indexed) {
      switch (token.kind) {
        case JsTokenKind.string:
          final goesOn =
              source[token.end - 1] == '{' ||
              (i + 1 < code.length && isJsMark(code[i + 1], '+'));
          _hostsIn(token.text, goesOn: goesOn).forEach(countHost);
          if (token.text.trim().toLowerCase() == webSessionHeader) {
            countApi(PluginApi.webSession);
          }
          final api = pluginApiNames[token.text];
          if (api != null && _isGlobalKey(code, i)) countApi(api);
        case JsTokenKind.name:
          if (_scrambledName.hasMatch(token.text)) scrambled.add(token.text);
          final api = pluginApiNames[token.text];
          if (api != null && !_isMember(code, i)) countApi(api);
        case JsTokenKind.comment ||
            JsTokenKind.regex ||
            JsTokenKind.number ||
            JsTokenKind.mark:
      }
    }
    _hostsOutsideText(source, tokens).forEach(countHost);
    if (!sure) {
      unsure = true;
      final (rawHosts, rawApis) = _rawScan(source);
      for (final host in rawHosts) {
        hosts.putIfAbsent(host, () => 1);
      }
      for (final api in rawApis) {
        apis.putIfAbsent(api, () => 1);
      }
    }
    notes.addAll(_aiNotes(name, tokens).take(maxAiNotes - notes.length));
  }
  return PackageFacts(
    hosts: {for (final host in hosts.keys.toList()..sort()) host: hosts[host]!},
    apis: {for (final api in PluginApi.values) api: ?apis[api]},
    fileCount: scripts.length + 1,
    bytes: bytes,
    hardToRead: longLine || unsure || scrambled.length > _maxScrambledNames,
    aiNotes: notes,
  );
}

/// The values a script can read from `localConfig` before the user changes
/// anything, or by picking one of the choices.
Iterable<String> _startValues(String manifestText) sync* {
  final Object? manifest;
  try {
    manifest = jsonDecode(manifestText);
  } on FormatException {
    return;
  }
  final fields = asObject(asObject(manifest)?['config'])?.values ?? const [];
  for (final field in fields) {
    final object = asObject(field);
    yield* switch (object?['default']) {
      final String text => [text],
      final List<Object?> list => list.whereType<String>(),
      final Map<Object?, Object?> map => map.values.whereType<String>(),
      _ => const [],
    };
    if (object?['options'] case final List<Object?> options) {
      for (final option in options) {
        if (asObject(option)?['value'] case final String value) yield value;
      }
    }
  }
}

/// The addresses in [text]; [goesOn] when the script adds something after it.
Iterable<String> _hostsIn(String text, {required bool goesOn}) {
  final matches = _address.allMatches(text).toList();
  if (matches.isEmpty) matches.addAll(_schemeless.allMatches(text));
  if (matches.isNotEmpty) {
    return [
      for (final m in matches)
        ?_hostOf(m[1]!, cut: goesOn && m.end == text.length),
    ];
  }
  final bare = _bareHost.firstMatch(text.trim())?[1]?.toLowerCase();
  return [if (bare != null) bare.startsWith('.') ? '*$bare' : bare];
}

/// Addresses in regexes, and in text the scanner took for code or a regex after
/// a `/` it read wrong.
Iterable<String> _hostsOutsideText(String source, List<JsToken> tokens) sync* {
  var i = 0;
  for (final match in _address.allMatches(source)) {
    while (i < tokens.length && tokens[i].end <= match.start) {
      i++;
    }
    final inside = i < tokens.length && tokens[i].start <= match.start
        ? tokens[i]
        : null;
    switch (inside?.kind) {
      case JsTokenKind.comment || JsTokenKind.string:
        break;
      // A real regex has its slashes escaped, and seldom holds a plain host.
      case JsTokenKind.regex when match[0]!.contains(_escapedSlash):
        final plain = _plainInRegex.matchAsPrefix(source, match.start)?[1];
        if (plain != null) yield plain.replaceAll(r'\.', '.').toLowerCase();
      case _:
        if (_hostOf(match[1]!, cut: false) case final host?) yield host;
    }
  }
}

/// Every address and host API named anywhere in [source], comments included,
/// for a file whose split into code and comments cannot be trusted. It may list
/// one that is only mentioned; it must not miss one that is used.
(Set<String>, Set<PluginApi>) _rawScan(String source) {
  final decoded = unescapeJs(source);
  // Both as written and decoded: decoding can join a name to what is before it.
  final texts = [source, if (decoded != source) decoded];
  return (
    {
      for (final text in texts)
        for (final piece in text.split(_quote))
          if (piece.isNotEmpty) ..._hostsIn(piece, goesOn: false),
    },
    {
      for (final text in texts)
        for (final m in _word.allMatches(text)) ?pluginApiNames[m[0]],
      if (decoded.toLowerCase().contains(webSessionHeader))
        PluginApi.webSession,
    },
  );
}

final _quote = RegExp('["\'`]');
final _word = RegExp(r'[\w$]+');

/// How the host [written] in an address is listed, or null when it is none.
/// [cut] when the script adds something right after it.
String? _hostOf(String written, {required bool cut}) {
  var host = written.replaceAll(r'\.', '.').toLowerCase();
  try {
    host = Uri.decodeComponent(host);
  } on ArgumentError {
    // A `%` with no two digits after it: list it as it is.
  } on FormatException {
    // `%ff` and the like, which is no UTF-8: list it as it is.
  }
  // `$1` in the text a `replace` puts in.
  host = host.replaceFirst(_replacePart, '*');
  final open = cut && host.endsWith('-');
  if (_ipv6.stringMatch(host) case final address?) return address;
  var end = host.length;
  while (end > 0 && _sentenceMarks.contains(host[end - 1])) {
    end--;
  }
  host = host.substring(0, end);
  if (!_letterOrDigit.hasMatch(host)) return null;
  // `https://api-${region}`: the first part alone is no host, unless a port
  // ends it (`http://nas:8080` + path).
  if (cut && host != 'localhost' && !host.contains(_dotOrPort)) return null;
  host = limitText(host, host.length);
  final runes = host.runes;
  // The end of a name says whose it is, so a long one loses its start.
  if (runes.length > _maxHostRunes) {
    host = '…${String.fromCharCodes(runes.skip(runes.length - _maxHostRunes))}';
  }
  return open ? '$host…' : host;
}

/// Whether the name at [i] of [code] is a member of an object with another
/// name (`api.fetch`). `globalThis.fetch`, `this.fetch` (the global object in a
/// plain function) and what follows an expression (`(globalThis).fetch`) count
/// as the host's: better one too many than one missed.
bool _isMember(List<JsToken> code, int i) {
  if (i == 0 || !isJsMemberMark(code[i - 1])) return false;
  return isJsMark(code[i - 1], '#') || _isOtherName(code, i - 2);
}

/// Whether the string at [i] of [code] is a key as in `globalThis['fetch']`.
bool _isGlobalKey(List<JsToken> code, int i) {
  var at = i - 1;
  while (at >= 0 && isJsMark(code[at], '(')) {
    at--;
  }
  if (at < 1 || !isJsMark(code[at], '[')) return false;
  final owner = code[at - 1];
  final follows =
      owner.kind == JsTokenKind.name ||
      const [')', ']', '.'].any((mark) => isJsMark(owner, mark));
  return follows && !_isOtherName(code, isJsMark(owner, '.') ? at - 2 : at - 1);
}

/// Whether the object at [i] of [code] (before the `?` of a `?.`) is a plain
/// name other than `globalThis` and `this`.
bool _isOtherName(List<JsToken> code, int i) {
  final at = i > 0 && isJsMark(code[i], '?') ? i - 1 : i;
  return at >= 0 &&
      code[at].kind == JsTokenKind.name &&
      code[at].text != 'globalThis' &&
      code[at].text != 'this';
}

/// Looks through each run of comments as one text, so a sentence split over
/// several `//` lines is still found.
Iterable<AiNote> _aiNotes(String file, List<JsToken> tokens) sync* {
  final text = StringBuffer();
  var first = 0;
  var last = 0;
  Iterable<AiNote> flush() sync* {
    final block = text.toString();
    text.clear();
    final lines = [
      for (final line in block.split('\n'))
        // A `*` that starts a line of a block comment is not in the sentence.
        line.replaceFirstMapped(_starLead, (m) => ' ' * m[0]!.length),
    ];
    var index = 0;
    var lineEnd = lines[0].length;
    var noted = -1;
    for (final match in _aiPhrases.allMatches(lines.join('\n'))) {
      while (match.start > lineEnd) {
        lineEnd += lines[++index].length + 1;
      }
      if (index == noted) continue;
      noted = index;
      yield (
        file: file,
        line: first + index,
        text: limitText(lines[index].trim(), _maxNoteRunes),
      );
    }
  }

  for (final token in tokens) {
    if (token.kind != JsTokenKind.comment) {
      if (text.isNotEmpty) yield* flush();
      continue;
    }
    if (text.isEmpty) {
      first = token.line;
    } else {
      text.write(token.line == last ? ' ' : '\n' * (token.line - last));
    }
    final body = token.text
        .replaceAll(_anyLineEnd, '\n')
        .replaceAll(_hiddenChars, '');
    text.write(body);
    last = token.line + '\n'.allMatches(body).length;
  }
  if (text.isNotEmpty) yield* flush();
}

final _hiddenChars = RegExp(r'\p{Cf}', unicode: true);
final _starLead = RegExp(r'^\s*\*+');
final _anyLineEnd = RegExp('\r\n|[\r\u2028\u2029]');
