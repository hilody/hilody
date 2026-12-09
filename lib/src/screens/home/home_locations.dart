import '../../library/domain/home/home_windows.dart';

/// Paths of the Home page's see-all pages. They sit under `/home`, in the Home
/// tab: the tab's `childPrefix` keeps Home selected on them.
abstract final class HomeLocations {
  static const String root = '/';
  static const String _base = '/home';

  /// Mới thêm; [choice] (a preset or a day range) travels as `?window=`. Null
  /// opens the page on the session's choice.
  static String added([HomeAddedChoice? choice]) =>
      choice == null ? '$_base/added' : '$_base/added?window=${choice.slug}';

  static const String memories = '$_base/memories';
  static const String albums = '$_base/albums';
  static const String artists = '$_base/artists';

  /// The choice a `window` query value stands for; null for a missing,
  /// malformed or reversed one (the page then uses the session's choice).
  static HomeAddedChoice? addedChoiceOf(String? window) =>
      HomeAddedChoice.fromSlug(window);
}
