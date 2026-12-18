import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';

void main() {
  test('musicServer uses the database glyph', () {
    expect(KIcons.musicServer, FluentIcons.database_24_regular);
  });
}
