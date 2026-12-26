import 'seekbar_skin_part.dart';
import 'skin_part.dart';

/// Every skin part this app knows, in stored order. Not const so a test can
/// add a part this build cannot draw yet, then put the list back.
List<SkinPart> appSkinParts = const [SeekbarSkinPart()];

/// Whether this build can draw the part called [name].
bool isDrawableSkinPart(String name) =>
    appSkinParts.any((part) => part.name == name && part.isDrawable);
