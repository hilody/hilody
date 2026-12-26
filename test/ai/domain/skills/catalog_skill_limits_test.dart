import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/domain/skills/ai_skill.dart';
import 'package:hilody/src/plugins/domain/skills/catalog_skill_parser.dart';

void main() {
  test('a catalog skill has the limits of a skill in the app', () {
    expect(catalogSkillNameMaxChars, skillNameMaxChars);
    expect(catalogSkillDescriptionMaxChars, skillDescriptionMaxChars);
    expect(catalogSkillToolsMax, skillToolsMax);
    for (final name in [
      'a',
      'get_queue',
      'mcp:server.tool(*)/x-1',
      't' * 64,
      't' * 65,
      '',
      'a b',
      'a,b',
      'tên',
      'a\n',
    ]) {
      expect(
        catalogSkillToolName.hasMatch(name),
        skillToolName.hasMatch(name),
        reason: name,
      );
    }
  });
}
