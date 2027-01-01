import 'dart:convert';

import '../config/config_field.dart';
import 'run_log_event.dart';

/// What replaces a hidden value.
const redactionMask = '***';

/// What replaces a path segment that looks like a token.
const _segmentMask = '…';

/// Shortest user-entered config value or hidden run input that is hidden
/// (shorter ones would blank ordinary words of a message).
const _minConfigLength = 4;

/// Shortest value of the other sources (storage, headers, tokens of a
/// multi-value setting) that is hidden.
const _minOtherLength = 8;

/// Shortest path segment of token characters that is hidden.
const _minSegmentLength = 16;

/// How many times a stored string is read as JSON inside another one.
const _maxJsonDepth = 3;

final _tokenSplit = RegExp(r'[\s,;]+');
final _lineSplit = RegExp(r'\r?\n');
final _tokenSegment = RegExp('^[A-Za-z0-9_-]{$_minSegmentLength,}\$');

/// Hides, in the text of a run log event, the values the app knows to be
/// secret: what the user typed into the plugin's settings, what the plugin
/// keeps in its storage, text added to the settings for one run, credential
/// headers the script sent, and (for a script whose input is not logged) the
/// input itself. Token-like path segments are hidden by shape.
///
/// Best effort: a script that prints a secret in another form (base64, split
/// in two) is not caught.
class LogRedactor {
  /// [storedConfig] is the stored value of each setting by key, [schema] the
  /// manifest's fields: only values the user typed are hidden (selects and
  /// toggles stay readable; a key not in the schema is hidden). [configAppend]
  /// are the run's own additions, [storageJsons] the plugin's storage before
  /// and after the run, [headerSecrets] the credential header values the
  /// fetch handler saw, [hiddenInput] the run input when it must not be
  /// logged.
  LogRedactor({
    List<ConfigField> schema = const [],
    Map<String, Object?> storedConfig = const {},
    Iterable<String> configAppend = const [],
    Iterable<String> storageJsons = const [],
    Iterable<String> headerSecrets = const [],
    Object? hiddenInput,
  }) : _saved = _build(
         userEnteredStrings(schema, storedConfig).followedBy(configAppend),
         storageJsons,
         headerSecrets,
       ),
       _typed = _encoded(_inputValues(hiddenInput));

  /// What the app holds on to: settings, storage and headers.
  final List<String> _saved;

  /// What the user typed into this run, when it must not be logged.
  final List<String> _typed;

  late final List<String> _secrets = [..._saved, ..._typed];

  /// [text] with every known secret replaced by [redactionMask].
  String text(String text) => _mask(text, _secrets);

  /// [host] through [text], ignoring case: a URL lowercases its host, so a
  /// value typed as `MyTenant` shows there as `mytenant`. Without
  /// [hideInput] only the saved values are hidden: a search word such as
  /// `music` must not blank part of the name shown back to the user.
  String host(String host, {bool hideInput = true}) =>
      _mask(host.toLowerCase(), hideInput ? _lowerSecrets : _lowerSaved);

  late final List<String> _lowerSecrets = _lower(_secrets);
  late final List<String> _lowerSaved = _lower(_saved);

  static List<String> _lower(List<String> secrets) => [
    for (final secret in secrets) secret.toLowerCase(),
  ];

  static String _mask(String text, List<String> secrets) {
    // Spans of every secret on the original text, merged, so the tail of a
    // second secret that overlaps the first is hidden too.
    final spans = <(int, int)>[];
    for (final secret in secrets) {
      var at = text.indexOf(secret);
      while (at >= 0) {
        spans.add((at, at + secret.length));
        at = text.indexOf(secret, at + 1);
      }
    }
    if (spans.isEmpty) return text;
    spans.sort((a, b) => a.$1.compareTo(b.$1));
    final out = StringBuffer();
    var cursor = 0;
    var (start, end) = spans.first;
    void flush() {
      out
        ..write(text.substring(cursor, start))
        ..write(redactionMask);
      cursor = end;
    }

    for (final (s, e) in spans.skip(1)) {
      if (s <= end) {
        if (e > end) end = e;
      } else {
        flush();
        (start, end) = (s, e);
      }
    }
    flush();
    out.write(text.substring(cursor));
    return out.toString();
  }

  /// Every string of a JSON-like [value] through [text].
  Object? deep(Object? value) => switch (value) {
    String() => text(value),
    List() => [for (final v in value) deep(v)],
    Map() => {for (final e in value.entries) e.key: deep(e.value)},
    _ => value,
  };

  /// A request path: every segment of 16 or more token characters first (a
  /// signed path, a token in the path; before the secrets, so a short secret
  /// inside it cannot break the shape), then the known secrets.
  String path(String path) => text(
    path
        .split('/')
        .map((s) => _tokenSegment.hasMatch(s) ? _segmentMask : s)
        .join('/'),
  );

  /// [event] with every text field redacted.
  RunLogEvent apply(RunLogEvent event) => RunLogEvent(
    time: event.time,
    installId: event.installId,
    pluginName: event.pluginName,
    version: event.version,
    script: event.script,
    query: deep(event.query),
    kind: event.kind,
    message: event.message == null ? null : text(event.message!),
    stack: event.stack == null ? null : text(event.stack!),
    console: [for (final line in event.console) text(line)],
    requests: [
      for (final r in event.requests)
        r.copyWith(host: host(r.host), path: path(r.path)),
    ],
  );
}

/// The strings of the settings the user typed: input text / multiline / url
/// and number (as text), list items, map keys and values. Selects and
/// toggles are left out; a stored key that is not in [schema] is kept (hiding
/// too much is the safe side).
Iterable<String> userEnteredStrings(
  List<ConfigField> schema,
  Map<String, Object?> stored,
) sync* {
  final fields = {for (final f in schema) f.key: f};
  for (final e in stored.entries) {
    final field = fields[e.key];
    final value = e.value;
    if (field is SelectField || field is ToggleField) continue;
    if (field is InputField &&
        (field.format == InputFormat.number ||
            field.format == InputFormat.integer) &&
        value is num) {
      yield value.toString();
    } else {
      yield* _stringLeaves(value);
    }
  }
}

List<String> _build(
  Iterable<String> config,
  Iterable<String> storageJsons,
  Iterable<String> headerSecrets,
) {
  final values = <String>{};
  for (final value in config) {
    if (value.length >= _minConfigLength) values.add(value);
    values.addAll(_urlParts(value));
    for (final token in value.split(_tokenSplit)) {
      if (token.length >= _minOtherLength) values.add(token);
    }
  }
  for (final json in storageJsons) {
    for (final value in storageStrings(json).expand(_withJsonStrings)) {
      if (value.length >= _minOtherLength) values.add(value);
    }
  }
  for (final value in headerSecrets) {
    if (value.isNotEmpty) values.add(value);
  }
  return _encoded(values);
}

/// The whole strings and lines of a run input that are long enough to hide.
Iterable<String> _inputValues(Object? input) sync* {
  for (final value in _stringLeaves(input, keys: false)) {
    if (value.length >= _minConfigLength) yield value;
    for (final line in value.split(_lineSplit)) {
      if (line.length >= _minConfigLength) yield line;
    }
  }
}

/// [values] as written and percent-encoded, each once.
List<String> _encoded(Iterable<String> values) => {
  for (final v in values) ...[v, Uri.encodeComponent(v), Uri.encodeFull(v)],
}.toList();

final _hostOfUrl = RegExp(r'^https?://(?:[^/?#@]*@)?([^/?#:]+)');

/// For a value that is an absolute http(s) URL: its host (as stored and
/// lowercased, the form a request record holds), its path, each path segment
/// and each query value, so a saved endpoint cannot be read back from the
/// pieces a request record keeps.
Iterable<String> _urlParts(String value) sync* {
  final uri = Uri.tryParse(value.trim());
  if (uri == null ||
      !uri.hasAuthority ||
      uri.host.isEmpty ||
      (uri.scheme != 'http' && uri.scheme != 'https')) {
    return;
  }
  final stored = _hostOfUrl.firstMatch(value.trim())?.group(1);
  for (final host in {?stored, uri.host, uri.host.toLowerCase()}) {
    if (host.length >= _minConfigLength) yield host;
  }
  final path = uri.path;
  if (path.length >= _minConfigLength && path != '/') yield path;
  for (final segment in uri.pathSegments) {
    if (segment.length >= _minOtherLength) yield segment;
  }
  for (final v in uri.queryParameters.values) {
    if (v.length >= _minOtherLength) yield v;
  }
}

/// The secrets a plugin's storage text holds: every string value, at any
/// depth. The map's own keys are the plugin's names, never secrets; keys of
/// maps below it are included only with [nestedKeys]. Nothing for text that
/// is empty or not JSON.
Iterable<String> storageStrings(String json, {bool nestedKeys = false}) {
  if (json.isEmpty) return const [];
  try {
    final decoded = jsonDecode(json);
    final values = decoded is Map ? decoded.values : [decoded];
    return values.expand((v) => _stringLeaves(v, keys: nestedKeys));
  } on FormatException {
    return const [];
  }
}

final _tokenLike = RegExp(r'^(?=.*[0-9])[A-Za-z0-9_.~+/=|%-]+$');

// [stored] and the token-like strings inside it when it is JSON text:
// `localStorage` holds only strings, so a script saves its tokens with
// `JSON.stringify`. Scripts cache whole pages the same way, and an artist named
// like the service must not hide its server name. A loop, not recursion: the
// nesting is the script's choice.
Iterable<String> _withJsonStrings(String stored) sync* {
  final pending = <(Object?, int)>[(stored, 0)];
  while (pending.isNotEmpty) {
    final (value, depth) = pending.removeLast();
    switch (value) {
      case String():
        if (depth == 0 || _tokenLike.hasMatch(value)) yield value;
        if (depth < _maxJsonDepth &&
            (value.startsWith('{') ||
                value.startsWith('[') ||
                value.startsWith('"'))) {
          try {
            pending.add((jsonDecode(value), depth + 1));
          } on FormatException {
            // Not JSON after all: the whole text is already a secret.
          }
        }
      case List():
        pending.addAll([for (final v in value) (v, depth)]);
      case Map():
        pending.addAll([for (final v in value.values) (v, depth)]);
    }
  }
}

// The strings of a JSON-like value: itself, list items, map keys (when
// [keys]) and values. Numbers and bools hold nothing to hide.
Iterable<String> _stringLeaves(Object? value, {bool keys = true}) =>
    switch (value) {
      String() => [value],
      List() => value.expand((v) => _stringLeaves(v, keys: keys)),
      Map() => [
        if (keys) ...value.keys.expand((k) => _stringLeaves(k, keys: keys)),
        ...value.values.expand((v) => _stringLeaves(v, keys: keys)),
      ],
      _ => const [],
    };
