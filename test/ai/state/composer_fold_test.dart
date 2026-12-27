import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/state/chat_view/composer_fold.dart';

void main() {
  bool folded({
    bool mobile = true,
    bool focused = false,
    String text = '',
    bool hasChips = false,
    bool hasSkill = false,
    bool panelOpen = false,
  }) => composerFolded(
    mobile: mobile,
    focused: focused,
    text: text,
    hasChips: hasChips,
    hasSkill: hasSkill,
    panelOpen: panelOpen,
  );

  final cases = <String, (bool, bool)>{
    'idle and empty on the phone': (folded(), true),
    'only blank text': (folded(text: '  \n '), true),
    'desktop shell': (folded(mobile: false), false),
    'focused': (folded(focused: true), false),
    'a draft': (folded(text: 'hi'), false),
    'an attached chip': (folded(hasChips: true), false),
    'a skill': (folded(hasSkill: true), false),
    'a sheet or picker open': (folded(panelOpen: true), false),
  };

  for (final MapEntry(key: name, value: (got, want)) in cases.entries) {
    test('$name: ${want ? 'folded' : 'whole'}', () => expect(got, want));
  }
}
