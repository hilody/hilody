import '../config/config_field.dart';
import 'chat_spec.dart';
import 'plugin_kind.dart';
import 'translate_spec.dart';

/// Optional `lyrics` capability block of a `lyrics` plugin (or a `streaming`
/// plugin that declares a `script.lyrics` entry). Advisory only for listing:
/// the host still accepts romanized/ruby output when a plugin omits it.
class LyricsSpec {
  const LyricsSpec({this.romanized = false, this.wordTimed = false});

  /// Whether the plugin advertises romanized or ruby output alongside lyrics.
  final bool romanized;

  /// Whether the plugin can answer with a time for each word.
  final bool wordTimed;

  @override
  bool operator ==(Object other) =>
      other is LyricsSpec &&
      other.romanized == romanized &&
      other.wordTimed == wordTimed;

  @override
  int get hashCode => Object.hash(romanized, wordTimed);
}

/// A checked `plugin.json`. Built by `parseManifest`; it is a read-only view:
/// what gets stored is the original text, so fields this model does not know
/// survive for later readers.
class PluginManifest {
  const PluginManifest({
    required this.apiVersion,
    required this.kind,
    required this.name,
    required this.version,
    required this.hosts,
    required this.scripts,
    this.author = '',
    this.description = '',
    this.languages = const [],
    this.regexp,
    this.webPage,
    this.lyrics,
    this.translate,
    this.romanize,
    this.chat,
    this.config = const [],
  });

  final int apiVersion;
  final PluginKind kind;
  final String name;
  final int version;
  final String author;
  final String description;

  /// Lower-case, deduplicated host entries (plain names; `*.` wildcards for
  /// a streaming plugin only), each already passed `hostListProblem`. May be
  /// empty. For information: a script's requests are not limited to them.
  final List<String> hosts;

  /// Normalized language keys the plugin serves (`vie`, `zho`); empty means
  /// global (any language).
  final List<String> languages;

  /// Every `script` entry, key to file name (`search` to `search.js`), in
  /// manifest order. All keys are kept, not just the ones the kind needs;
  /// `kind.requiredScripts` are guaranteed present.
  final Map<String, String> scripts;

  /// `metadata.regexp`: a pattern the streaming engine uses to match links
  /// to this plugin. Checked to compile as a Dart `RegExp`, kept as text.
  ///
  /// Untrusted: a backtracking pattern can run for minutes. Never match it on
  /// the UI isolate without a bound: use QuickJS with the run interrupt, or a
  /// short-lived isolate with a timeout, and cap the input length.
  final String? regexp;

  /// `metadata.webPage`: the plugin's site, only ever opened in a WebView (the
  /// app never fetches it itself). `https` on a public host name.
  final Uri? webPage;

  /// Optional `lyrics` block; only allowed on `lyrics` plugins and `streaming`
  /// plugins that declare `script.lyrics`.
  final LyricsSpec? lyrics;

  /// The `translate` block; set exactly for a translate-family plugin.
  final TranslateSpec? translate;

  /// The `romanize` block of an `ai-translate` plugin; null when it cannot
  /// transliterate.
  final TranslateSpec? romanize;

  /// The `chat` block; set exactly for an `ai-chat` plugin.
  final ChatSpec? chat;

  /// Config fields in manifest order.
  final List<ConfigField> config;

  /// Every file name `scripts` points at, each once.
  Set<String> get scriptFiles => scripts.values.toSet();

  /// Fields the user types a web address into (`format: url`, as an input or
  /// a list): the install screen tells the user the plugin will contact it.
  List<ConfigField> get userEndpointFields => [
    for (final field in config)
      if ((field is InputField && field.format == InputFormat.url) ||
          (field is ListField && field.format == ListFormat.url))
        field,
  ];
}
