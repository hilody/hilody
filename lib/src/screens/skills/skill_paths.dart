import '../../ai/ui/ai_settings_link.dart';

/// Locations of the repository skill pages under Settings › AI chat › Skill.
abstract final class SkillPaths {
  /// Where a repository skill page leads back to.
  static const home = aiSettingsSkillsLocation;

  /// The page of the listed or installed skill [installId].
  static String page(String installId) =>
      '$aiSettingsSkillsLocation/store/${Uri.encodeComponent(installId)}';
}
