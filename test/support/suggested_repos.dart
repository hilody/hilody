import 'package:hilody/src/plugins/domain/catalog/suggested_repo.dart';

const hilodySkinsRepoUrl =
    'https://raw.githubusercontent.com/hilody/hilody-skins/main/skins.json';

/// A suggested list like the published one.
const List<SuggestedRepo> testSuggestedRepos = [
  SuggestedRepo(
    name: 'Hilody skin',
    url: hilodySkinsRepoUrl,
    kinds: {SuggestedRepoKind.skin},
    description: {
      'vi': 'Kiểu thanh tua do Hilody làm.',
      'en': 'Seek bar styles made by Hilody.',
    },
    coveredBy: {
      'https://raw.githubusercontent.com/hilody/hilody-skins/refs/heads/main/skins.json',
    },
  ),
  SuggestedRepo(
    name: 'Hilody Plugins',
    url: 'https://raw.githubusercontent.com/hilody/hilody-plugins/main/plugins-basic.json',
    kinds: {SuggestedRepoKind.plugin},
    description: {
      'vi': 'Lời bài hát, dịch, thông tin bài và AI.',
      'en': 'Lyrics, translation, song info and AI.',
    },
    coveredBy: {
      'https://raw.githubusercontent.com/hilody/hilody-plugins/main/plugins.json',
      'https://raw.githubusercontent.com/hilody/hilody-plugins/refs/heads/main/plugins-basic.json',
      'https://raw.githubusercontent.com/hilody/hilody-plugins/refs/heads/main/plugins.json',
    },
  ),
  SuggestedRepo(
    name: 'Hilody skill',
    url: 'https://raw.githubusercontent.com/hilody/hilody-plugins/main/skills.json',
    kinds: {SuggestedRepoKind.skill},
    description: {
      'vi': 'Lời dặn dùng lại cho Trò chuyện AI, do Hilody làm.',
      'en': 'Reusable instructions for AI chat, made by Hilody.',
    },
  ),
];
