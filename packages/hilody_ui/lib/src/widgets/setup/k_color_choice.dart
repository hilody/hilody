import 'package:material_ui/material_ui.dart' show Color;

/// What the user picked in `showKColorPicker`: the colour the app gives that
/// place ([KColorChoice.app]), or a colour of their own ([KColorChoice.custom]).
sealed class KColorChoice {
  const KColorChoice();

  /// The place follows the app again (the "Màu app" tile).
  const factory KColorChoice.app() = KColorChoiceApp;

  /// A picked colour; alpha is always opaque.
  const factory KColorChoice.custom(Color color) = KColorChoiceCustom;
}

final class KColorChoiceApp extends KColorChoice {
  const KColorChoiceApp();

  @override
  bool operator ==(Object other) => other is KColorChoiceApp;

  @override
  int get hashCode => (KColorChoiceApp).hashCode;
}

final class KColorChoiceCustom extends KColorChoice {
  const KColorChoiceCustom(this.color);

  final Color color;

  @override
  bool operator ==(Object other) =>
      other is KColorChoiceCustom && other.color == color;

  @override
  int get hashCode => Object.hash(KColorChoiceCustom, color);
}
