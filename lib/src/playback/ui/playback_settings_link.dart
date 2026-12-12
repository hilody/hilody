/// Where Settings › Playback lives. The playback module cannot import the
/// screens that own the route, so the location is declared here and the
/// route reads it.
const String playbackSettingsLocation = '/settings/playback';

/// Section id of the sound block in `?section=`; the page registers it.
const String playbackSettingsSoundSection = 'sound';

/// Settings › Playback scrolled to the sound block with the section pulsed
/// once. Where the ReplayGain row of the sound sheet leads.
const String playbackSoundSettingsLocation =
    '$playbackSettingsLocation?section=$playbackSettingsSoundSection';
