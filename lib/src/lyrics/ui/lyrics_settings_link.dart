/// Where Settings › Lyrics lives. The lyrics module cannot import the screens
/// that own the route, so the location is declared here and the route reads it.
const String lyricsSettingsLocation = '/settings/lyrics';

/// Settings › Lyrics › Transliteration.
const String lyricsReadingSettingsLocation = '$lyricsSettingsLocation/reading';

/// Settings › Lyrics › Lyrics in Now Playing.
const String lyricsNowPlayingSettingsLocation =
    '$lyricsSettingsLocation/now-playing';

/// The plugin store filtered to lyrics plugins (`?kind=lyrics`), where "Thêm
/// nguồn lời trực tuyến" leads. Same reason as [lyricsSettingsLocation]: the
/// store route belongs to `screens/plugins`, which this module cannot import.
const String lyricsPluginStoreLocation = '/settings/plugins?kind=lyrics';

/// Section id of the online sources in `?section=`; the page registers it.
const String lyricsSettingsSourcesSection = 'sources';

/// Section id of the translation block in `?section=`; the page registers it.
const String lyricsSettingsTranslationSection = 'translation';

/// Settings › Lyrics scrolled to "Nguồn lời trực tuyến" with the section
/// pulsed once. Where the ⚙ of the lyrics modals and a plugin page lead.
const String lyricsSourcesSettingsLocation =
    '$lyricsSettingsLocation?section=$lyricsSettingsSourcesSection';

/// Settings › Lyrics scrolled to "Dịch lời" with the section pulsed once.
/// Where the ⚙ of the Dịch lời modal leads.
const String lyricsTranslationSettingsLocation =
    '$lyricsSettingsLocation?section=$lyricsSettingsTranslationSection';
