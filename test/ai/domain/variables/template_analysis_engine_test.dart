import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/domain/conversation/parts.dart';
import 'package:hilody/src/ai/domain/variables/template_analysis.dart';
import 'package:hilody/src/ai/domain/variables/variable_filler.dart';

import '../tools/fake_tool_env.dart';

void main() {
  test('composer treats unknown as literal', () async {
    final text = 'say {{nope}}';
    expect(analyzeTemplate(text, (_) => true).invalidAsSaved, isTrue);
    final r = await fillVariables(
      text: text,
      env: fakeEnv(),
      groupEnabled: (_) => true,
      varBypass: false,
    );
    expect((r as FillDone).parts, [const TextPart('say {{nope}}')]);
  });
}
