import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:hilody/src/text/data/dict_catalog_client.dart';
import 'package:hilody/src/text/domain/romanizer.dart';
import 'package:hilody/src/text/state/text_providers.dart';

import 'support/harness.dart';

/// The real engine over the bridge, as the app wires it. No dictionary is
/// installed by this test: Korean and kana need none.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('the native engine reads Korean and kana', (tester) async {
    final app = await startHilody(tester);
    final romanizer = app.container.read(romanizerProvider);

    final korean = await romanizer.read(['사랑해'], ReadingLang.ko);
    expect(korean.lines['사랑해']?.text, 'saranghae');
    expect(korean.usedDictionary, isFalse);

    final kana = await romanizer.read(['さくら'], ReadingLang.ja);
    expect(kana.lines['さくら']?.text, 'sakura');

    expect(dictionaryFormatVersion(), greaterThan(0));
    expect(app.container.read(textEngineVersionProvider), isNot('?'));
  });
}
