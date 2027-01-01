import '../package/plugin_kind.dart';

/// Scripts whose input lines may be written to the plugin's run log.
const _loggedInputScripts = {
  'music.search',
  'music.lyrics',
  'lyrics.search',
  'lyrics.get',
  'info.search',
};

/// Longest `configAppend` value, in characters.
const maxConfigAppendChars = 1000;

/// Makes a run a streaming run: the script may `emit` events and read
/// streamed `fetch` bodies.
class StreamOptions {
  const StreamOptions({required this.idle, required this.onEvent});

  /// Longest wait for data in one stream read.
  final Duration idle;

  /// Receives each `emit` of the script as JSON text, in order. Called only
  /// while the run is in flight: never after the run returned its outcome. A
  /// throw is logged by type and does not end the run.
  final void Function(String eventJson) onEvent;
}

/// One run of one script of one installed plugin.
class PluginRunRequest {
  PluginRunRequest({
    required this.installId,
    required this.script,
    this.input = const {},
    required this.timeout,
    this.configAppend = const {},
    this.kinds = const {},
    bool? logInput,
    this.logText = true,
    this.stream,
    this.persistStorage = true,
    this.urgent = false,
    this.forPlayback = false,
    this.pausesOnRateLimit = true,
    this.stillWanted,
    this.expectedVersion,
    this.expectedInstalledAt,
    this.webSession = false,
  }) : logInput = logInput ?? _loggedInputScripts.contains(script);

  final String installId;

  /// A script key of the manifest (`music.search`, `lyrics.get`, ...).
  final String script;

  /// What the script's `execute(input)` receives: any JSON value (null, bool,
  /// num, String, List, or Map with String keys, nested). It is JSON-encoded
  /// for the engine; a value `jsonEncode` refuses makes the run
  /// `RunFailed(internal)`.
  final Object? input;

  /// Base time limit of the script, before the allowance for the pause
  /// between its requests.
  final Duration timeout;

  /// Text added, for this run only, to the stored-or-default value of a
  /// declared `text` input (joined by a new line). Never saved.
  final Map<String, String> configAppend;

  /// The plugin kinds this caller may run (lyrics callers `{lyrics}`,
  /// translation the translate family). Empty means no check; a live row of
  /// another kind is `RunUnavailable(notInstalled)`: a removed id can be
  /// installed again as another kind with the same name and author.
  final Set<PluginKind> kinds;

  /// Whether the input may be written to the run log. Defaults to true for
  /// the music and lyrics searches and lyrics reads, false for every other
  /// script.
  final bool logInput;

  /// False: the logs keep only the failure kind, status codes, durations and
  /// the masked host names: no input, console, stack, error message, method or
  /// path.
  final bool logText;

  /// Non-null: a streaming run (own admission slot, 300 s wall, events to
  /// [StreamOptions.onEvent]). Null: a normal run.
  final StreamOptions? stream;

  /// False: the run starts with empty storage and what it writes is never
  /// saved (chat runs).
  final bool persistStorage;

  /// The current track needs this run now: priority admission, bounded by
  /// `urgentAdmissionWait`, then `RunBusy`.
  final bool urgent;

  /// The result starts or keeps playback now: may take the slot reserved for
  /// it, ahead of every waiter, bounded by `urgentAdmissionWait` like [urgent].
  final bool forPlayback;

  /// False: a rate-limited script error of this run leaves the plugin
  /// unpaused. For a run whose limit must not stop the plugin's other
  /// scripts (a lyrics lookup must not stop playback); its caller keeps its
  /// own wait.
  final bool pausesOnRateLimit;

  /// Asked once the run has waited for its gate and slot, just before the
  /// engine starts: false ends it `RunCancelled(caller)`, nothing sent. A run
  /// already started is not affected.
  final bool Function()? stillWanted;

  /// The plugin version the caller planned this run for. Another installed
  /// version ends it `RunCancelled(pluginChanged)`, nothing sent. Null: any.
  final int? expectedVersion;

  /// The install it planned for: another one under the same id ends the same
  /// way. Null: any.
  final int? expectedInstalledAt;

  /// The run may ask for the site cookies, if the user allowed this plugin.
  /// Every run the user (or their playback and automatic lookups) starts sets
  /// it, never a run the AI makes. `prepareRun` refuses it for AI plugins.
  final bool webSession;
}
