import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/plugins/domain/skins/lyrics_skin_part.dart';
import 'package:hilody/src/plugins/domain/skins/seekbar_skin_part.dart';
import 'package:hilody/src/plugins/domain/skins/skin_parts.dart';

/// Reads packages as a build that draws no lyrics part does, for one test. The
/// app's package reader runs in an isolate, which does not see this: pass
/// `reader: (b) async => readSkinPackage(b)`.
void hideLyricsPart() {
  final before = appSkinParts;
  appSkinParts = const [SeekbarSkinPart(), LyricsSkinPart()];
  addTearDown(() => appSkinParts = before);
}
