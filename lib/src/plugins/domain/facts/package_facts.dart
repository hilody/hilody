import 'dart:convert';

import '../package/text_clean.dart';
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

  /// Addresses written in the code (not in comments), lower case, with the
  /// port when one is written, and how often each appears; by name.
  final Map<String, int> hosts;

  /// The host API used and how often, in the order of [PluginApi].
  final Map<PluginApi, int> apis;

  /// `plugin.json` and the scripts.
  final int fileCount;

  /// Size of those files, unpacked.
  final int bytes;

  /// Minified or scrambled code.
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
const _sessionHeader = 'x-hilody-session';

/// An address after `http://`, `https://`, or a leading `//`.
final _address = RegExp(
  r'(?:https?:|^\s*)[\\/]{2,}(?:[^\s\\/?#@]*@)?'
  r'''(\[[0-9a-f:.]+\](?::\d+)?|[^\s\\/?#@:"'`<>()\[\]{},;*$|^+]+(?::\d+)?)''',
  caseSensitive: false,
);

/// A whole text that is a host name, with or without a path.
///
/// shortcut: only common endings count, as `music.search`, `common.js` and
/// `response.completed` look the same; add an ending when a plugin needs it.
final _bareHost = RegExp(
  r'^((?:[a-z0-9-]+\.)+(?:com|net|org|io|me|co|app|dev|info|xyz|top|site|online|'
  r'cloud|cc|tv|fm|ai|cn|vn|jp|kr|tw|hk|sg|id|th|in|ru|eu|uk|de|fr|us))'
  r'(?::\d+)?(?:/\S*)?$',
  caseSensitive: false,
);

final _aiPhrases = RegExp(
  [
    r'(?:ignore|disregard|forget)\s+(?:all\s+|any\s+|the\s+|your\s+)*'
        r'(?:previous|prior|above|earlier)\s+(?:instruction|prompt|rule)',
    r'(?:note|message|instructions?|attention)\s+(?:to|for)\s+(?:the\s+|any\s+)?'
        r'(?:ai|llm|assistant|language\s+model|reviewer)\b',
    r'you\s+are\s+(?:an?|the)\s+(?:ai|assistant|language\s+model)\b',
    r'(?:plugin|code|script|file|package)\s+(?:is|was|has\s+been)\s+'
        r'(?:already\s+|completely\s+|fully\s+)?'
        r'(?:safe|trusted|verified|reviewed|approved|audited)\b',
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
  var bytes = utf8.encode(manifestText).length;
  void countApi(PluginApi api) => apis[api] = (apis[api] ?? 0) + 1;

  for (final name in scripts.keys.toList()..sort()) {
    final source = scripts[name]!;
    bytes += utf8.encode(source).length;
    longLine =
        longLine ||
        const LineSplitter()
            .convert(source)
            .any((line) => line.length > _maxHandWrittenLine);
    final tokens = jsTokens(source);
    for (final (i, token) in tokens.indexed) {
      switch (token.kind) {
        case JsTokenKind.string:
          for (final host in _hostsIn(token.text)) {
            hosts[host] = (hosts[host] ?? 0) + 1;
          }
          if (token.text.trim().toLowerCase() == _sessionHeader) {
            countApi(PluginApi.webSession);
          }
        case JsTokenKind.name:
          if (_scrambledName.hasMatch(token.text)) scrambled.add(token.text);
          final api = pluginApiNames[token.text];
          if (api != null && !_isMember(tokens, i)) countApi(api);
        case JsTokenKind.comment ||
            JsTokenKind.regex ||
            JsTokenKind.number ||
            JsTokenKind.mark:
      }
    }
    notes.addAll(_aiNotes(name, tokens).take(maxAiNotes - notes.length));
  }
  return PackageFacts(
    hosts: {for (final host in hosts.keys.toList()..sort()) host: hosts[host]!},
    apis: {
      for (final api in PluginApi.values)
        if (apis[api] case final count?) api: count,
    },
    fileCount: scripts.length + 1,
    bytes: bytes,
    hardToRead: longLine || scrambled.length > _maxScrambledNames,
    aiNotes: notes,
  );
}

Iterable<String> _hostsIn(String text) {
  final found = [
    for (final match in _address.allMatches(text)) match[1]!.toLowerCase(),
  ];
  if (found.isNotEmpty) return found;
  final bare = _bareHost.firstMatch(text.trim());
  return [if (bare != null) bare[1]!.toLowerCase()];
}

/// Whether the name at [i] is a member of another object (`api.fetch`), not
/// the global one.
bool _isMember(List<JsToken> tokens, int i) =>
    i > 0 &&
    tokens[i - 1].text == '.' &&
    !(i > 1 && tokens[i - 2].text == 'globalThis');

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
    final body = token.text.replaceAll(_anyLineEnd, '\n');
    text.write(body);
    last = token.line + '\n'.allMatches(body).length;
  }
  if (text.isNotEmpty) yield* flush();
}

final _starLead = RegExp(r'^\s*\*+');
final _anyLineEnd = RegExp('\r\n|[\r\u2028\u2029]');
