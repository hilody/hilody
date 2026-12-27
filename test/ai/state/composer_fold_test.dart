import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/state/chat_view/composer_fold.dart';
import 'package:hilody/src/ai/state/chat_view/composer_view.dart';

void main() {
  bool folded({
    bool mobile = true,
    bool focused = false,
    String text = '',
    bool hasChips = false,
    bool hasSkill = false,
    ComposerNotice? notice,
    bool panelOpen = false,
  }) => composerFolded(
    mobile: mobile,
    focused: focused,
    text: text,
    hasChips: hasChips,
    hasSkill: hasSkill,
    notice: notice,
    panelOpen: panelOpen,
  );

  final cases = <String, (bool, bool)>{
    'idle and empty on the phone': (folded(), true),
    'only blank text': (folded(text: '  \n '), true),
    'the no-tools note': (folded(notice: const NoticeNoTools('m1')), true),
    'desktop shell': (folded(mobile: false), false),
    'focused': (folded(focused: true), false),
    'a draft': (folded(text: 'hi'), false),
    'an attached chip': (folded(hasChips: true), false),
    'a skill': (folded(hasSkill: true), false),
    'a note to act on': (folded(notice: const NoticeSendFailed()), false),
    'a removed plugin': (folded(notice: const NoticeRemoved()), false),
    'a reinstalled plugin': (
      folded(notice: const NoticeReinstalled('Claude')),
      false,
    ),
    'a sheet or picker open': (folded(panelOpen: true), false),
  };

  for (final MapEntry(key: name, value: (got, want)) in cases.entries) {
    test('$name: ${want ? 'folded' : 'whole'}', () => expect(got, want));
  }
}
