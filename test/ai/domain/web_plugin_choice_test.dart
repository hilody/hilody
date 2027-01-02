import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/domain/settings/web_plugin_choice.dart';

void main() {
  String? choose(String? stored, List<String> installed) =>
      resolveWebPlugin(stored: stored, installedIds: installed);

  test('the picked plugin, else the only one, else none', () {
    expect(choose('b', ['a', 'b']), 'b');
    expect(choose('gone', ['a']), 'a');
    expect(choose(null, ['a']), 'a');
    expect(choose('gone', ['a', 'b']), isNull);
    expect(choose(null, ['a', 'b']), isNull);
    expect(choose('a', []), isNull);
  });
}
