import '../../ai/ui/ai_settings_link.dart';

/// Locations of the repository skill pages under Settings › AI chat › Skill.
abstract final class SkillPaths {
  /// The store, where a skill page leads back to.
  static const home = aiSettingsSkillStoreLocation;

  static const repositories = '$home/repositories';

  /// The page of the listed or installed skill [installId].
  static String page(String installId) =>
      '$home/${Uri.encodeComponent(installId)}';
}
