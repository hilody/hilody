/// Where a colour comes from.
enum KColorSource { cover, wallpaper, custom }

/// Words of [KColorSourcePicker], from the app's translations.
class KColorSourceLabels {
  const KColorSourceLabels({
    required this.title,
    required this.caption,
    required this.sourceGroup,
    required this.image,
    required this.custom,
    required this.imageGroup,
    required this.cover,
    required this.wallpaper,
    required this.imageNote,
    required this.light,
    required this.dark,
    required this.followsLight,
    required this.separateDark,
    required this.customNote,
  });

  final String title;
  final String caption;

  /// Spoken name of the "from an image / custom" control and of the two cards.
  final String sourceGroup;
  final String imageGroup;

  final String image;
  final String custom;
  final String cover;
  final String wallpaper;

  /// Under the cards: which colour is used when the image gives none.
  final String imageNote;

  final String light;
  final String dark;

  /// Second line of the dark box while it has no colour of its own.
  final String followsLight;
  final String separateDark;
  final String customNote;
}
