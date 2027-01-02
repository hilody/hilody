/// Reading of a `plugin.json` written with `metadata.type` and one-word script
/// names, so plugins installed that way keep running. The stored text is never
/// rewritten. Temporary: goes once every plugin uses `role.verb` names.
library;

import 'plugin_kind.dart';

const _renames = <PluginKind, Map<String, String>>{
  PluginKind.streaming: {
    'search': 'music.search',
    'stream': 'music.stream',
    'home': 'music.home',
    'genre': 'music.genre',
    'album': 'music.album',
    'artist': 'music.artist',
    'playlist': 'music.playlist',
    'related': 'music.related',
    'autocomplete': 'music.suggest',
    'resolve': 'music.link',
    'lyrics': 'music.lyrics',
  },
  PluginKind.lyrics: {'search': 'lyrics.search', 'lyrics': 'lyrics.get'},
  PluginKind.metadata: {'song': 'info.search'},
  PluginKind.translate: {'translate': 'translate.lines'},
  PluginKind.aiTranslate: {
    'translate': 'translate.lines',
    'romanize': 'romanize.lines',
  },
  PluginKind.aiChat: {'chat': 'chat.reply'},
};

/// The kind [type] named in the old form; null for a kind that never had one.
PluginKind? oldFormKind(Object? type) {
  final kind = PluginKind.fromWire(type);
  return _renames.containsKey(kind) ? kind : null;
}

/// [scripts] under today's names and the `usesAi` that [type] stood for, or
/// null when this is not the old form: it has a name this app knows, or [type]
/// is none of the old ones. Other keys are kept.
({Map<String, String> scripts, bool usesAi})? readOldForm(
  Object? type,
  Map<String, String> scripts,
) {
  final kind = oldFormKind(type);
  if (kind == null || scripts.keys.any(isRoleScript)) return null;
  final names = _renames[kind]!;
  return (
    scripts: Map.unmodifiable({
      for (final MapEntry(:key, :value) in scripts.entries)
        names[key] ?? key: value,
    }),
    usesAi: kind == PluginKind.aiTranslate || kind == PluginKind.aiChat,
  );
}
