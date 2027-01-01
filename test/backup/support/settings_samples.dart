import 'package:hilody/src/ai/data/ai_settings_store.dart';
import 'package:hilody/src/fonts/domain/font_setting.dart';
import 'package:hilody/src/library/domain/browse/browse_items.dart';
import 'package:hilody/src/library/domain/browse/list_sort.dart';
import 'package:hilody/src/library/domain/browse/list_view_prefs.dart';
import 'package:hilody/src/library/domain/library_tabs.dart';
import 'package:hilody/src/library/domain/scan/format_groups.dart';
import 'package:hilody/src/library/domain/scan/read_rules.dart';
import 'package:hilody/src/library/state/browse/list_prefs_providers.dart';
import 'package:hilody/src/library/state/info/song_details_providers.dart';
import 'package:hilody/src/library/state/library_tabs_providers.dart';
import 'package:hilody/src/library/state/playlists/playlist_prefs_providers.dart';
import 'package:hilody/src/library/state/scan/album_grouping_settings.dart';
import 'package:hilody/src/library/state/scan/read_rules_settings.dart';
import 'package:hilody/src/library/state/scan/scan_settings.dart';
import 'package:hilody/src/lyrics/domain/local_lyrics_pick.dart';
import 'package:hilody/src/lyrics/domain/lyrics_display_prefs.dart';
import 'package:hilody/src/lyrics/domain/reading/reading_prefs.dart';
import 'package:hilody/src/lyrics/domain/translation/translation_size.dart';
import 'package:hilody/src/lyrics/state/lyrics_settings.dart';
import 'package:hilody/src/lyrics/state/reading/reading_settings.dart';
import 'package:hilody/src/lyrics/state/translation/translation_settings.dart';
import 'package:hilody/src/lyrics/ui/song_info/song_info_lyrics_prefs.dart';
import 'package:hilody/src/online/state/source/online_source_prefs_provider.dart';
import 'package:hilody/src/platform/domain/setting.dart';
import 'package:hilody/src/platform/domain/settings_store.dart';
import 'package:hilody/src/playback/domain/now_playing_cover.dart';
import 'package:hilody/src/playback/domain/playback_settings.dart';
import 'package:hilody/src/playback/domain/replay_gain.dart';
import 'package:hilody/src/playback/domain/seek_bar_style.dart';
import 'package:hilody/src/playback/domain/seek_paint.dart';
import 'package:hilody/src/playback/domain/seek_style_choice.dart';
import 'package:hilody/src/playback/domain/seek_style_tuning.dart';
import 'package:hilody/src/playback/domain/small_player.dart';
import 'package:hilody/src/plugins/domain/package/translate_spec.dart'
    show translationLanguageCodes;
import 'package:hilody/src/screens/settings/state/app_color_settings.dart';
import 'package:hilody/src/screens/settings/state/appearance_settings.dart';
import 'package:hilody/src/screens/settings/state/display_settings.dart';
import 'package:hilody_ui/hilody_ui.dart' show KRowNumberStyle;

/// A stored value of one exported setting: what the store holds, what the app
/// keeps of it, and what it keeps of nothing stored.
///
/// [read] reads the setting as the app does; null where it is declared inline.
typedef SettingSample = ({
  Object? stored,
  Object? kept,
  Object? unset,
  void Function(SettingsStore store)? read,
});

SettingSample _of<T>(Setting<T> setting, Object? stored) => (
  stored: stored,
  kept: setting.encode(setting.decode(stored)),
  unset: setting.encode(setting.defaultValue),
  read: (store) => readSetting(store, setting),
);

SettingSample _flip(Setting<bool> setting) =>
    _of(setting, !setting.defaultValue);

SettingSample _pick<T extends Enum>(Setting<T> setting, List<T> values) =>
    _of(setting, values.lastWhere((v) => v != setting.defaultValue).name);

/// Declared inline, with no constant to ask: the default is written here.
SettingSample _plain(Object stored, Object unset) =>
    (stored: stored, kept: stored, unset: unset, read: null);

const _skin = 'skin:skin-0123456789abcdef0123456789abcdef';

/// One value, never the default, for every exported key.
Map<String, SettingSample> settingSamples() => {
  'ai.instructions': _of(aiInstructionsSetting, 'Answer briefly'),
  'ai.prompts': _of(aiPromptsSetting, [
    {'label': 'Mine', 'body': 'Do it', 'enabled': true, 'edited': false},
  ]),
  'app.color_source': _of(appColorConfigSetting, {
    'kind': 'wallpaper',
    'customLight': null,
    'customDark': null,
    'separateDark': false,
    'lastImage': 'wallpaper',
  }),
  'app.font': _of(fontSetting, 'sample-font'),
  'app.language': _of(savedAppLanguageSetting, 'vi'),
  'app.motion': _flip(motionSetting),
  'app.pure_black': _flip(pureBlackSetting),
  'app.text_scale': _of(textScaleSetting, 125),
  'app.theme': _pick(themeChoiceSetting, ThemeChoice.values),
  'appearance.bubble_buttons': _pick(
    bubbleButtonsSetting,
    BubbleButtons.values,
  ),
  'appearance.bubble_fade': _of(bubbleFadeSetting, 60),
  'appearance.bubble_hide_after': _of(bubbleHideAfterSetting, 7),
  'appearance.bubble_place': _of(bubblePlaceSetting, {
    'side': 'left',
    'height': 0.25,
  }),
  'appearance.bubble_turn': _flip(bubbleTurnSetting),
  'appearance.bubble_turn_tucked': _flip(bubbleTurnTuckedSetting),
  'appearance.now_playing_cover': _pick(
    nowPlayingCoverSetting,
    NowPlayingCoverKind.values,
  ),
  'appearance.small_player': _pick(smallPlayerSetting, SmallPlayer.values),
  'cloud.fullRescanInterval': _plain('7d', '1d'),
  'cloud.useMeteredData': _plain(true, false),
  'library.album_by_album_artist': _flip(albumByAlbumArtistSetting),
  'library.album_by_year': _flip(albumByYearSetting),
  'library.artist_keep_whole': _of(artistKeepWholeSetting, [
    'Earth, Wind & Fire',
  ]),
  'library.artist_separators': _of(artistSeparatorsSetting, [';', '&']),
  'library.artist_tab_role': _pick(artistTabRoleSetting, ArtistRole.values),
  'library.compact_folders': _flip(compactFoldersSetting),
  'library.dedup_by_file_name': _flip(dedupByFileNameSetting),
  'library.format_groups': _of(formatGroupsSetting, [allFormatGroupIds.first]),
  'library.genre_keep_whole': _of(genreKeepWholeSetting, ['Rhythm & Blues']),
  'library.genre_separators': _of(genreSeparatorsSetting, ['|']),
  'library.language_source': _of(
    languageSourceSetting,
    LanguageSource.values
        .firstWhere(
          (v) =>
              v != languageSourceSetting.defaultValue &&
              v != LanguageSource.detectedOnly,
        )
        .name,
  ),
  'library.list_views': _of(libraryListViewsSetting, {
    'lists': <String, Object?>{},
    'folderView': FolderView.flat.name,
  }),
  'library.min_duration_ms': _of(minDurationMsSetting, 60000),
  'library.min_size_bytes': _of(minSizeBytesSetting, 200000),
  'library.number_style': _pick(numberStyleSetting, KRowNumberStyle.values),
  'library.playlist_track_sorts': _of(playlistTrackSortsSetting, {
    'pl-1': [
      {'by': criteriaOf(BrowseList.playlistTracks).last.name, 'desc': true},
    ],
  }),
  'library.respect_nomedia': _flip(respectNomediaSetting),
  'library.skip_short_tracks': _flip(skipShortTracksSetting),
  'library.song_info_show_empty': _flip(songInfoShowEmptySetting),
  'library.tabs': _of(libraryTabsSetting, {
    'order': <String>[],
    'disabled': [LibraryTab.values.last.name],
  }),
  'lyrics.align': _pick(lyricsAlignSetting, LyricsAlign.values),
  'lyrics.auto_return': _pick(lyricsAutoReturnSetting, LyricsAutoReturn.values),
  'lyrics.auto_search': _flip(lyricsAutoSearchSetting),
  'lyrics.chat_reply': _flip(lyricsChatReplySetting),
  'lyrics.dim': _pick(lyricsDimSetting, LyricsDim.values),
  'lyrics.font_scale': _pick(lyricsFontScaleSetting, LyricsFontScale.values),
  'lyrics.hint': _flip(lyricsHintSetting),
  'lyrics.info_show_timestamps': _flip(lyricsInfoShowTimestampsSetting),
  'lyrics.local_first': _pick(lyricsLocalFirstSetting, LocalFirst.values),
  'lyrics.now_playing_place': _pick(
    lyricsNowPlayingPlaceSetting,
    LyricsNowPlayingPlace.values,
  ),
  'lyrics.reading.ai_plugin': _of(readingAiPluginSetting, {
    'id': 'plugin-a',
    'installedAt': 5,
  }),
  'lyrics.reading.enabled': _flip(readingEnabledSetting),
  'lyrics.reading.ja_style': _pick(
    readingJaStyleSetting,
    JaReadingStyle.values,
  ),
  'lyrics.reading.ko_style': _pick(
    readingKoStyleSetting,
    KoReadingStyle.values,
  ),
  'lyrics.reading.size': _pick(readingSizeSetting, ReadingSize.values),
  'lyrics.reading.source': _pick(
    readingSourceSetting,
    ReadingSourceMode.values,
  ),
  'lyrics.reading.zh_style': _pick(
    readingZhStyleSetting,
    ZhReadingStyle.values,
  ),
  'lyrics.style': _of(lyricsStyleChoiceSetting, _skin),
  'lyrics.translation.display': _pick(
    translationDisplaySetting,
    TranslationDisplay.values,
  ),
  'lyrics.translation.on': _flip(translationOnSetting),
  'lyrics.translation.service': _of(translationServiceSetting, 'plugin-a'),
  'lyrics.translation.size': _pick(
    translationSizeSetting,
    TranslationSize.values,
  ),
  'lyrics.translation.target': _of(
    translationTargetSetting,
    translationLanguageCodes.first,
  ),
  'online.sources': _of(onlineSourcePrefsSetting, {
    'used': {'plugin-a': 1},
    'pins': ['plugin-a'],
  }),
  'playback.equalizer': _of(equalizerSetting, {
    'enabled': true,
    'gains': [1.0, 0.0],
    'preset': 'mine',
    'auto_volume': false,
  }),
  'playback.equalizer_presets': _of(equalizerPresetsSetting, [
    {
      'id': 'mine',
      'name': 'Mine',
      'gains': [1.0, 0.0],
    },
  ]),
  'playback.fade_in_ms': _of(fadeInMsSetting, 500),
  'playback.fade_out_ms': _of(fadeOutMsSetting, 1000),
  'playback.history_enabled': _flip(historyEnabledSetting),
  'playback.listen_rule': _of(listenRuleSetting, {
    'afterMs': 10000,
    'percent': 75,
  }),
  'playback.own_volume': _flip(ownVolumeSetting),
  'playback.pause_at_silence': _flip(pauseAtSilenceSetting),
  'playback.previous_button': _pick(
    previousButtonSetting,
    PreviousButtonPolicy.values,
  ),
  'playback.replay_gain_mode': _pick(
    replayGainModeSetting,
    ReplayGainMode.values,
  ),
  'playback.replay_gain_preamp_db': _of(replayGainPreampSetting, 3.0),
  'playback.replay_gain_prevent_clipping': _flip(
    replayGainPreventClippingSetting,
  ),
  'playback.resume_after_silence_min': _of(resumeAfterSilenceMinSetting, 15),
  'playback.seek_bar_fallback': _pick(
    seekBarFallbackSetting,
    SeekBarFallback.values,
  ),
  'playback.seek_bar_paint': _of(seekPaintSetting, {
    'mode': 'gradient',
    'a': '#112233',
    'b': 'app',
  }),
  'playback.seek_bar_style': _of(seekStyleChoiceSetting, _skin),
  'playback.seek_bar_tuning': _of(seekStyleTuningSetting, {
    'flat': {
      seekOptionKeysOf('flat')!.keys.first: seekOptionKeysOf('flat')!
          .values
          .first
          .last,
    },
  }),
  'playback.seek_skin_random': _flip(seekSkinRandomSetting),
  'playback.seek_skin_random_builtins': _flip(seekSkinRandomBuiltinsSetting),
  'playback.preload_next': _flip(preloadNextSetting),
};
