import '../package/lyrics_spec.dart';
import 'lyrics_skin_part.dart';
import 'seekbar_skin_part.dart';
import 'skin_part.dart';

/// Every skin part this app knows, in stored order. Not final so a test can
/// change what is drawn, then put the list back. A new isolate starts with the
/// default list, so such a test must read packages without `Isolate.run`.
List<SkinPart> appSkinParts = const [
  SeekbarSkinPart(),
  LyricsSkinPart(
    kinds: {
      LyricsSkinKind.chat,
      LyricsSkinKind.route,
      LyricsSkinKind.scene,
      LyricsSkinKind.code,
      LyricsSkinKind.dialog,
    },
  ),
];

/// Whether this build can draw the part called [name].
bool isDrawableSkinPart(String name) =>
    appSkinParts.any((part) => part.name == name && part.isDrawable);
