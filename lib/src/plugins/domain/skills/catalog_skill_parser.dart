import '../catalog/catalog.dart';
import '../package/json_read.dart';
import '../package/package_limits.dart';
import '../package/package_problem.dart';

// The limits of a skill in the app: `plugins` cannot import `ai`, a test
// compares both sides.
const catalogSkillNameMaxChars = 40;
const catalogSkillDescriptionMaxChars = 1024;
const catalogSkillToolsMax = 64;
final catalogSkillToolName = RegExp(r'^[A-Za-z0-9_.:*()/-]{1,64}$');

final _id = RegExp(r'^[a-z0-9][a-z0-9_-]{0,63}$');

typedef ParsedCatalogSkills = ({
  List<CatalogSkillEntry> skills,
  List<NewerCatalogSkill> newerSkills,
  int dropped,
});

/// Parses the optional root `skills` array of a repository catalog. A bad
/// value drops only this section.
///
/// `id` and `schema` are read first: an entry of a newer schema may change or
/// lack any other field, so none of them is checked.
ParsedCatalogSkills parseCatalogSkills(
  JsonObject root, {
  required Uri? Function(Object? value) resolveReference,
}) {
  final raw = root['skills'];
  if (raw is! List || raw.length > maxCatalogEntries) {
    return (
      skills: const [],
      newerSkills: const [],
      dropped: raw is List ? raw.length : 0,
    );
  }
  final skills = <CatalogSkillEntry>[];
  final newerSkills = <NewerCatalogSkill>[];
  final ids = <String>{};
  var dropped = 0;
  for (final item in raw) {
    final object = asObject(item);
    final id = object?['id'];
    final schema = object?['schema'];
    if (object == null ||
        id is! String ||
        !_id.hasMatch(id) ||
        schema is! int ||
        schema < 1) {
      dropped++;
      continue;
    }
    if (schema > supportedSkillSchema) {
      if (ids.add(id)) {
        newerSkills.add((id: id, schema: schema));
      } else {
        dropped++;
      }
      continue;
    }
    final entry = _skillEntry(id, object, resolveReference);
    if (entry == null || !ids.add(id)) {
      dropped++;
      continue;
    }
    skills.add(entry);
  }
  return (
    skills: List.unmodifiable(skills),
    newerSkills: List.unmodifiable(newerSkills),
    dropped: dropped,
  );
}

CatalogSkillEntry? _skillEntry(
  String id,
  JsonObject json,
  Uri? Function(Object? value) resolveReference,
) {
  final version = json['version'];
  if (version is! int || version < 1 || version > maxPackageVersion) {
    return null;
  }
  final name = _text(json['name'], min: 1, max: catalogSkillNameMaxChars);
  final description = _text(
    json['description'],
    min: 1,
    max: catalogSkillDescriptionMaxChars,
    keepNewlines: true,
  );
  final author = _text(json['author'], max: 80, optional: true);
  final tools = _tools(json['tools']);
  if (name == null || description == null || author == null || tools == null) {
    return null;
  }
  final path = resolveReference(json['path']);
  if (path == null) return null;
  final size = json['size'];
  if (size is! int || size < 1 || size > maxSkillFileBytes) return null;
  final sha256 = json['sha256'];
  if (sha256 is! String || !catalogSha256Pattern.hasMatch(sha256)) {
    return null;
  }
  return CatalogSkillEntry(
    id: id,
    version: version,
    name: name,
    description: description,
    author: author,
    tools: tools,
    path: path,
    size: size,
    sha256: sha256.toLowerCase(),
  );
}

List<String>? _tools(Object? value) {
  if (value is! List || value.length > catalogSkillToolsMax) return null;
  for (final item in value) {
    if (item is! String || !catalogSkillToolName.hasMatch(item)) return null;
  }
  return List<String>.unmodifiable(value);
}

String? _text(
  Object? value, {
  int min = 0,
  required int max,
  bool optional = false,
  bool keepNewlines = false,
}) {
  try {
    return readText(
      value,
      'catalog',
      min: min,
      max: max,
      optional: optional,
      keepNewlines: keepNewlines,
    );
  } on PackageProblemError {
    return null;
  }
}
