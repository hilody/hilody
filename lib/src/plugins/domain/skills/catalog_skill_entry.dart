const supportedSkillSchema = 1;

/// A skill listed with a schema this app does not know: nothing else of it
/// was read.
typedef NewerCatalogSkill = ({String id, int schema});

/// One skill of [supportedSkillSchema] in a repository catalog's root
/// `skills` array.
class CatalogSkillEntry {
  const CatalogSkillEntry({
    required this.id,
    required this.version,
    required this.name,
    required this.description,
    required this.tools,
    required this.path,
    required this.size,
    required this.sha256,
    this.author = '',
  });

  /// Unique within the catalog.
  final String id;
  final int version;
  final String name;
  final String description;

  /// '' when absent.
  final String author;

  /// Tool names, known to this app or not.
  final List<String> tools;

  /// Absolute address of the SKILL.md file.
  final Uri path;
  final int size;

  /// Lower-case hex.
  final String sha256;
}
