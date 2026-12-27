part of 'k_floating_pill.dart';

/// Tucks and wakes one [KFloatingPill] from outside.
///
/// Both commands do nothing while no pill holds the controller, and while a
/// finger is on the pill. A hidden pill, or one not laid out yet, takes them
/// and shows the result when it is next drawn. Not to be called during a build.
class KFloatingPillController {
  _KFloatingPillState? _pill;

  /// Whether the pill stands half past the edge; false while none is held.
  bool get tucked => _pill?._mover.tucked ?? false;

  /// Tucks the pill at once, also with [KFloatingPill.hideAfter] null, under
  /// keyboard focus or a screen reader.
  void tuck() => _pill?._command(tuck: true);

  /// Brings a tucked pill back, takes the floor there is now and counts the
  /// quiet time anew. With [animate]
  /// false it takes its place without moving there, so it can be measured
  /// after the next frame.
  void wake({bool animate = true}) =>
      _pill?._command(tuck: false, animate: animate);
}
