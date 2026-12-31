import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/state/chat_view/composer_fold.dart';

void main() {
  bool folded({
    bool mobile = true,
    bool focused = false,
    bool blank = true,
    bool panelOpen = false,
  }) => composerFolded(
    mobile: mobile,
    focused: focused,
    blank: blank,
    panelOpen: panelOpen,
  );

  final cases = <String, (bool, bool)>{
    'idle and empty on the phone': (folded(), true),
    'desktop shell': (folded(mobile: false), false),
    'focused': (folded(focused: true), false),
    'something written': (folded(blank: false), false),
    'a sheet or picker open': (folded(panelOpen: true), false),
  };

  for (final MapEntry(key: name, value: (got, want)) in cases.entries) {
    test('$name: ${want ? 'folded' : 'whole'}', () => expect(got, want));
  }
}
