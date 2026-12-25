/// Where Settings › AI chat lives. The AI chat module cannot import the
/// screens that own the route, so the location is declared here and the route
/// reads it (the chat UI imports these, never `SettingsPaths`).
const String aiSettingsLocation = '/settings/ai';

/// The Tools sub-page of Settings › AI chat.
const String aiSettingsToolsLocation = '$aiSettingsLocation/tools';

/// The Skill sub-page of Settings › AI chat.
const String aiSettingsSkillsLocation = '$aiSettingsLocation/skills';

/// The repository skill store, under the Skill sub-page.
const String aiSettingsSkillStoreLocation = '$aiSettingsSkillsLocation/store';

/// The plugin store filtered to AI chat plugins (`?kind=aiChat`), where
/// "Thêm dịch vụ AI" leads. Same reason as [aiSettingsLocation]: the store
/// route belongs to `screens/plugins`.
const String aiPluginStoreLocation = '/settings/plugins?kind=aiChat';
