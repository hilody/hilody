import '../config/config_field.dart';
import 'chat_spec.dart';
import 'plugin_kind.dart';
import 'translate_spec.dart';

/// Optional `lyrics` capability block of a plugin with a `lyrics.get` or
/// `music.lyrics` script. Advisory only for listing:
/// the host still accepts romanized/ruby output when a plugin omits it.
class LyricsSpec {
  const LyricsSpec({
    this.romanized = false,
    this.synced = false,
    this.wordTimed = false,
  });

  /// Whether the plugin advertises romanized or ruby output alongside lyrics.
  final bool romanized;

  /// Whether the plugin can answer with a time for each line.
  final bool synced;

  /// Whether the plugin can answer with a time for each word.
  final bool wordTimed;

  @override
  bool operator ==(Object other) =>
      other is LyricsSpec &&
      other.romanized == romanized &&
      other.synced == synced &&
      other.wordTimed == wordTimed;

  @override
  int get hashCode => Object.hash(romanized, synced, wordTimed);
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
    required this.scripts,
    this.author = '',
    this.description = '',
    this.languages = const [],
    this.regexp,
    this.webPage,
    this.usesAi = false,
    this.aiAccess = true,
    this.oldForm = false,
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

  /// Normalized language keys the plugin serves (`vie`, `zho`); empty means
  /// global (any language).
  final List<String> languages;

  /// Every `script` entry, key to file name (`music.search` to `search.js`), in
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

  /// `metadata.usesAi`: the package sends what it is given to an AI, so its
  /// runs never get a signed-in web session. Always true for a chat.
  final bool usesAi;

  /// `metadata.aiAccess`: false keeps this music source and its songs from the
  /// app's AI.
  final bool aiAccess;

  /// Written with `metadata.type` and one-word script names: its `lyrics.get`
  /// takes a bare id and it keeps no `cacheStorage`.
  final bool oldForm;

  /// Optional `lyrics` block; only allowed with a `lyrics.get` or
  /// `music.lyrics` script.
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

  /// A music source that can play: a streaming plugin without a
  /// `music.stream` script is view only.
  bool get playsMusic =>
      kind == PluginKind.streaming && scripts.containsKey('music.stream');

  /// Every file name `scripts` points at, each once.
  Set<String> get scriptFiles => scripts.values.toSet();
}
