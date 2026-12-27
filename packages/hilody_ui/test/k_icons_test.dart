import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';

void main() {
  test('chat and message glyphs each have their own meaning', () {
    final glyphs = {
      KIcons.channel,
      KIcons.group,
      KIcons.inbox,
      KIcons.video,
      KIcons.report,
      KIcons.artistsMany,
      KIcons.volume,
    };
    expect(glyphs, hasLength(7));
  });
}
