import 'package:hilody/src/ai/domain/skills/store_skill.dart';
import 'package:hilody/src/plugins/domain/skills/catalog_skill_entry.dart';

const storeSkillRepo = 'https://a/x.json';

/// What an install of the skill `run` stores.
StoreSkillPack storeSkillPack({
  int version = 1,
  String name = 'Running',
  List<String> tools = const ['get_queue'],
}) => StoreSkillPack(
  entry: CatalogSkillEntry(
    id: 'run',
    version: version,
    name: name,
    description: 'd',
    author: 'minhtune',
    tools: tools,
    path: Uri.parse('https://a/SKILL.md'),
    size: 1,
    sha256: 'h$version',
  ),
  repoUrl: storeSkillRepo,
  name: name,
  description: 'd',
  instructions: 'v$version',
  tools: tools,
);
