/// What a plugin does. Read from its script names and `usesAi` by
/// [pluginKindOf]; [wire] is the app's own word for it (`plugins.kind`).
enum PluginKind {
  lyrics('lyrics', ['lyrics.search', 'lyrics.get']),
  translate('translate', ['translate.lines']),
  aiTranslate('ai-translate', ['translate.lines']),
  streaming('streaming', ['music.search']),
  metadata('metadata', ['info.search']),
  aiChat('ai-chat', ['chat.reply']),
  web('web', ['web.search']);

  const PluginKind(this.wire, this.requiredScripts);

  /// The stored text, and the `type` an older catalog writes.
  final String wire;

  /// Script keys the manifest must declare for this kind, in report order.
  final List<String> requiredScripts;

  /// Whether this kind belongs to the translation family (`translate` and
  /// `ai-translate` may replace each other on update).
  bool get isTranslation => this == translate || this == aiTranslate;

  /// The kind whose wire name is [value], or null (also for non-strings).
  static PluginKind? fromWire(Object? value) {
    for (final kind in values) {
      if (kind.wire == value) return kind;
    }
    return null;
  }
}

/// The roles this app knows and the scripts of each. A script is named
/// `role.verb`; a name without a dot is the plugin's own.
const _roleVerbs = {
  'music': {
    'search',
    'stream',
    'home',
    'genre',
    'album',
    'artist',
    'playlist',
    'related',
    'suggest',
    'link',
    'lyrics',
  },
  'lyrics': {'search', 'get'},
  'info': {'search'},
  'translate': {'lines'},
  'romanize': {'lines'},
  'chat': {'reply'},
  'web': {'search'},
};

/// The role of [script], or null: an unknown role, an unknown verb of a known
/// role, or a plugin's own name.
String? _roleOf(String script) {
  final dot = script.indexOf('.');
  if (dot < 0) return null;
  final role = script.substring(0, dot);
  final known = _roleVerbs[role]?.contains(script.substring(dot + 1)) ?? false;
  return known ? role : null;
}

/// Whether [script] is a name this app knows.
bool isRoleScript(String script) => _roleOf(script) != null;

/// The one place a package's kind comes from, for manifests and catalogs:
/// its script names and `usesAi`. Null: this app cannot run it.
PluginKind? pluginKindOf(Iterable<String> scripts, {required bool usesAi}) {
  final roles = {for (final script in scripts) ?_roleOf(script)};
  // `web` next to another role never changes what a package already is.
  if (roles.length > 1) roles.remove('web');
  if (roles.length == 1) {
    return switch (roles.single) {
      'chat' => PluginKind.aiChat,
      'translate' => usesAi ? PluginKind.aiTranslate : PluginKind.translate,
      _ when usesAi => null,
      'music' => PluginKind.streaming,
      'lyrics' => PluginKind.lyrics,
      'info' => PluginKind.metadata,
      'web' => PluginKind.web,
      _ => null,
    };
  }
  final aiReading =
      usesAi &&
      roles.length == 2 &&
      roles.contains('translate') &&
      roles.contains('romanize');
  return aiReading ? PluginKind.aiTranslate : null;
}
