/// What is switched off on this device no file switches back on, for the app
/// or for one song: all of it is decided here. What a file loses to this is
/// dealt with: it does not wait and is not invalid.
library;

import 'package:hilody/src/foundation/undo_break.dart';

import '../../../database/tables/lyrics_tables.dart' show LyricsChoiceMode;
import '../../../lyrics/domain/reading/reading_prefs.dart';
import '../../../platform/domain/settings_store.dart';

const _styleSettings = <String, List<Enum>>{
  'lyrics.reading.ja_style': JaReadingStyle.values,
  'lyrics.reading.zh_style': ZhReadingStyle.values,
  'lyrics.reading.ko_style': KoReadingStyle.values,
};

/// The stored value that means off, per setting.
final _offSettings = <String, Object>{
  'lyrics.auto_search': false,
  'lyrics.reading.enabled': false,
  for (final key in _styleSettings.keys) key: 'off',
};

/// Whether [value] would switch on what is off here. A value of the wrong type
/// reads as the default, which is on.
bool turnsBackOn(SettingsStore store, String key, Object? value) {
  const breaks = {
    'lyrics.auto_search': 70,
    'lyrics.reading.enabled': 71,
    'lyrics.reading.ja_style': 72,
    'lyrics.reading.zh_style': 73,
    'lyrics.reading.ko_style': 74,
  };
  if (undoBreak == breaks[key]) return false;
  final off = _offSettings[key];
  return off != null && store.read(key) == off && value != off;
}

/// A song whose lyrics are off here keeps that.
const lyricsChoiceUpdates =
    "track_lyrics_choices.mode <> '${LyricsChoiceMode.off}'";

/// What a later reading line sets over the row of this device. No source of
/// its own leaves the one chosen here: none would follow the setting of the
/// app, which may read by AI.
const readingMerge = {
  'enabled':
      'CASE WHEN track_reading_prefs.enabled = 0 THEN 0 '
      'ELSE excluded.enabled END',
  'style':
      "CASE WHEN track_reading_prefs.style = 'off' THEN 'off' "
      'ELSE excluded.style END',
  'source': 'coalesce(excluded.source, track_reading_prefs.source)',
};

/// The style of a reading line `x` for the song `m`. The style of a song wins
/// over the one of the app, so for a song read by AI one of a language that is
/// off here is NULL, unless this song already shows that language. A song read
/// another way sends nothing, and the setting may come from the same file.
String fileReadingStyle(SettingsStore store) {
  final off = [
    for (final MapEntry(:key, value: styles) in _styleSettings.entries)
      if (store.read(key) == 'off')
        for (final style in styles)
          if (style.name != 'off') "'${style.name}'",
  ].join(', ');
  // The names are constants: the value of the setting stays out of the SQL.
  final ai = ReadingSourceMode.aiPlugin.name;
  final appSource = store.read('lyrics.reading.source') == ai ? ai : 'auto';
  return 'CASE WHEN x.style IN ($off) '
      'AND coalesce(x.source, (SELECT q.source FROM track_reading_prefs AS q '
      "WHERE q.track_id = m.track_id), '$appSource') = '$ai' "
      'AND NOT EXISTS '
      '(SELECT 1 FROM track_reading_prefs AS p '
      'WHERE p.track_id = m.track_id AND p.style IN ($off)) '
      'THEN NULL ELSE x.style END';
}
