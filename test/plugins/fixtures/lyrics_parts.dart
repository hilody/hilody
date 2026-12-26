import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/plugins/domain/package/lyrics_spec.dart';
import 'package:hilody/src/plugins/domain/skins/lyrics_skin_part.dart';
import 'package:hilody/src/plugins/domain/skins/seekbar_skin_part.dart';
import 'package:hilody/src/plugins/domain/skins/skin_parts.dart';

/// Turns the hidden lyrics part on for one test. The app's package reader runs
/// in an isolate, which does not see this: pass
/// `reader: (b) async => readSkinPackage(b)`.
void showLyricsPart() {
  final before = appSkinParts;
  appSkinParts = const [
    SeekbarSkinPart(),
    LyricsSkinPart(
      kinds: {LyricsSkinKind.chat, LyricsSkinKind.route, LyricsSkinKind.scene},
    ),
  ];
  addTearDown(() => appSkinParts = before);
}
