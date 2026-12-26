import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:super_sliver_list/super_sliver_list.dart';

/// Where the current line sits in the view: 40 % down from the top.
const double lyricsAnchor = 0.4;

/// Lines short of the target a far glide jumps to before gliding the rest:
/// close enough to be built, far enough to read as movement.
const int _approachLines = 3;

/// The scrolling of the synced lyrics view: keeping the current line at
/// [anchor] and telling the user's scrolling from the view's own. The
/// state that mixes it in sets [lineIndex], answers [lineCount],
/// [builtLine] and [autoReturnDelay], and gives [listController] to its lazy
/// list.
///
/// Only the lines near the viewport exist. A line that is built is revealed
/// through its render object, so the glide is exact; one that is not (a seek
/// or a return from far away) is reached through [listController], which
/// jumps on estimated heights and corrects them as the lines lay out, without
/// building the lines in between.
///
/// Only [scroll] moves, never an enclosing scrollable. A scroll the view did
/// not start (drag, wheel, trackpad, keyboard) stops auto-scroll and turns
/// [paused] on; the line comes back through [backToLine] (the back button) or,
/// when [autoReturnDelay] is set, by itself after that long without input.
mixin SyncedLyricsScroll<T extends StatefulWidget> on State<T> {
  late final ScrollController scroll;
  late final ValueListenable<bool>? _pulling;

  // Null when no reveal is pending. An instant reanchor takes precedence
  // over any number of line changes during the same pull.
  bool? _pendingAnimation;
  final listController = ListController();

  /// The current line, -1 before the first.
  int lineIndex = -1;

  /// True while the user has taken over: the back button is shown and line
  /// changes do not scroll.
  final ValueNotifier<bool> _paused = ValueNotifier(false);

  /// Which way the current line lies from the anchor while the user has the
  /// scroll (the back button's arrow); none otherwise. Notifies only on a
  /// change, so a scroll does not rebuild anything unless the arrow flips.
  final ValueNotifier<KLocateSide> locateSide = ValueNotifier(KLocateSide.none);

  /// Set while this view moves its own scroll position, so that move is not
  /// taken for the user's.
  bool scrollingItself = false;

  /// Counts this view's own scrolls: an animation replaced by a newer one
  /// completes early and must not clear [scrollingItself] for the newer.
  int _scrollGeneration = 0;
  Timer? _autoReturn;
  double? _viewportHeight;

  /// The line at the anchor when the user last scrolled, and whether a resize
  /// is about to put it back.
  int? _readingLine;
  bool _restoring = false;
  bool _resizedAgain = false;
  bool _noting = false;

  /// Number of lines in the list.
  int get lineCount;

  /// The element of line [index] when it is built (near the viewport), else
  /// null.
  BuildContext? builtLine(int index);

  /// Seconds without input before the view returns by itself; null = never.
  Duration? get autoReturnDelay;

  /// Where the current line sits, as a share of the height.
  double get anchor => lyricsAnchor;

  /// False: the top of the line's [anchor] point meets the same point of the
  /// view. True: its bottom edge stands at [anchor], and a line too tall for
  /// that keeps its top at [_tallTop].
  bool get anchorsFoot => false;

  /// True: the line's top edge stands at [anchor].
  bool get anchorsTop => false;

  static const double _tallTop = 0.12;

  /// [want], the offset that stands the current line's [object] at [anchor],
  /// moved for what else has to be in view.
  double keptOffset(RenderObject object, double want) => want;

  /// The offset of a view that stands its current line by a rule of its own;
  /// null for one anchored as the style says.
  double? ownOffset(RenderObject object) => null;

  /// Whether [ownOffset] places the line.
  bool get placesItself => false;

  double _revealOffset(RenderObject object) {
    if (ownOffset(object) case final want?) return want;
    final viewport = RenderAbstractViewport.of(object);
    if (anchorsTop) {
      return keptOffset(
        object,
        viewport.getOffsetToReveal(object, 0).offset -
            anchor * scroll.position.viewportDimension,
      );
    }
    if (!anchorsFoot) {
      return viewport.getOffsetToReveal(object, anchor).offset;
    }
    final height = scroll.position.viewportDimension;
    final foot =
        viewport.getOffsetToReveal(object, 1).offset + (1 - anchor) * height;
    final top =
        viewport.getOffsetToReveal(object, 0).offset - _tallTop * height;
    return foot < top ? foot : top;
  }

  bool get paused => _paused.value;

  /// [paused], to listen to.
  ValueListenable<bool> get pausedChanges => _paused;

  int get _target => lineIndex < 0 ? 0 : lineIndex;

  @override
  void initState() {
    super.initState();
    final scope = KPullScope.maybeOf(context);
    scroll = scope == null ? ScrollController() : KPullScrollController();
    _pulling = scope?.pulling;
    _pulling?.addListener(_onPullChanged);
  }

  void _onPullChanged() {
    final animate = _pendingAnimation;
    if (_pulling!.value || animate == null) return;
    _pendingAnimation = null;
    // The scroll position still has to finish ending its drag. Starting
    // a glide synchronously here would let goBallistic cancel it.
    scheduleMicrotask(() {
      if (mounted && !paused) _reveal(animate: animate);
    });
  }

  /// Cancels the timer and the controllers; call from `dispose`.
  void disposeScroll() {
    _pulling?.removeListener(_onPullChanged);
    _autoReturn?.cancel();
    locateSide.dispose();
    _paused.dispose();
    listController.dispose();
    scroll.dispose();
  }

  RenderObject? _renderOf(int index) {
    final object = builtLine(index)?.findRenderObject();
    return object != null && object.attached ? object : null;
  }

  /// Scrolls so the current line (the first before any) sits at the anchor.
  void reveal({required bool animate}) => _reveal(animate: animate);

  /// [approached]: a jump has brought the line close. [footed]: that jump was
  /// already put right, so no further one is.
  void _reveal({
    required bool animate,
    bool approached = false,
    bool footed = false,
  }) {
    if (_pulling?.value == true) {
      _pendingAnimation = animate && (_pendingAnimation ?? true);
      return;
    }
    if (!scroll.hasClients || lineCount == 0 || !listController.isAttached) {
      return;
    }
    final index = _target;
    final instant = !animate || MediaQuery.disableAnimationsOf(context);
    final object = _renderOf(index);
    if (object == null) {
      _revealUnbuilt(index, instant: instant || approached, footed: footed);
      return;
    }
    final position = scroll.position;
    final target = _revealOffset(object)
        .clamp(position.minScrollExtent, position.maxScrollExtent);
    if ((target - position.pixels).abs() < 0.5) return;
    scrollingItself = true;
    final generation = ++_scrollGeneration;
    if (instant) {
      scroll.jumpTo(target);
      scrollingItself = false;
      return;
    }
    // A line can be tapped while the view moves to the next one.
    final glide = position is KPullScrollPosition
        ? position.glideTo(
            target,
            duration: KMotion.lyricStep,
            curve: KMotion.lyricStepCurve,
          )
        : scroll.animateTo(
            target,
            duration: KMotion.lyricStep,
            curve: KMotion.lyricStepCurve,
          );
    glide.whenComplete(() {
      if (generation != _scrollGeneration) return;
      scrollingItself = false;
      // A finger or a drag stops the glide short of its end.
      if ((position.pixels - target).abs() < 0.5) _settle(generation);
    });
  }

  /// Rows laid out during a glide can be taller or shorter than estimated, and
  /// the glide still ends where it was first aimed: glide on to the right
  /// place, until nothing is left to correct.
  void _settle(int generation) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || paused || generation != _scrollGeneration) return;
      _reveal(animate: true, approached: true);
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  /// The line is far from the viewport. Instant: jump onto it. Otherwise jump
  /// a few lines short of it, on the side the view comes from, and glide the
  /// rest on the next frame once the line is built.
  void _revealUnbuilt(
    int index, {
    required bool instant,
    required bool footed,
  }) {
    var jumpTo = index;
    if (!instant) {
      final range = listController.visibleRange;
      final fromBelow = range != null && index < range.$1;
      jumpTo = (fromBelow ? index + _approachLines : index - _approachLines)
          .clamp(0, lineCount - 1);
    }
    final generation = ++_scrollGeneration;
    scrollingItself = true;
    listController.jumpToItem(
      index: jumpTo,
      scrollController: scroll,
      alignment: anchor,
    );
    // The list corrects its estimates in the next layout and may move the
    // position again: that is still this view's own scroll.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || generation != _scrollGeneration) return;
      scrollingItself = false;
      if (paused) return;
      if (!instant) {
        _reveal(animate: true, approached: true);
      } else if ((anchorsFoot || anchorsTop || placesItself) && !footed) {
        // The jump put a point of the line at the anchor, not its edge.
        _reveal(animate: false, approached: true, footed: true);
      }
    });
  }

  /// Puts the current line back at the anchor after this frame, without a
  /// glide, unless the user has taken over.
  void revealAfterLayout() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !paused) reveal(animate: false);
    });
  }

  /// Notes the line at the anchor once this frame has laid out: a jump brings
  /// lines that are not built yet when it is reported.
  void _noteReadingLine() {
    if (_noting) return;
    _noting = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _noting = false;
      // Not while a resize is being undone: the line there has drifted.
      if (!mounted || !paused || _restoring) return;
      _readingLine = _lineAtAnchor() ?? _readingLine;
    });
  }

  /// The built line nearest the anchor.
  int? _lineAtAnchor() {
    final range = listController.isAttached
        ? listController.visibleRange
        : null;
    if (range == null || !scroll.hasClients) return null;
    int? nearest;
    var distance = double.infinity;
    for (var i = range.$1; i <= range.$2 && i < lineCount; i++) {
      final object = _renderOf(i);
      if (object == null) continue;
      final target = RenderAbstractViewport.of(object)
          .getOffsetToReveal(object, lyricsAnchor)
          .offset;
      final away = (target - scroll.position.pixels).abs();
      if (away < distance) {
        nearest = i;
        distance = away;
      }
    }
    return nearest;
  }

  /// The area or the lines changed size. After this frame the current line is
  /// back at the anchor, or, while the user has the scroll, the line they were
  /// reading.
  void keepPlaceAfterLayout() {
    if (!paused) return revealAfterLayout();
    if (_readingLine == null) return;
    if (_restoring) {
      // System insets can reach the page a frame after the turn.
      _resizedAgain = true;
      return;
    }
    _restoring = true;
    WidgetsBinding.instance.addPostFrameCallback((_) => _restore());
  }

  /// Jumps back to the line read, once more when the size changed meanwhile.
  void _restore() {
    _resizedAgain = false;
    if (!mounted) return;
    if (!paused || !scroll.hasClients || !listController.isAttached) {
      _restoring = false;
      return;
    }
    final generation = ++_scrollGeneration;
    scrollingItself = true;
    listController.jumpToItem(
      index: _readingLine!.clamp(0, lineCount - 1),
      scrollController: scroll,
      alignment: lyricsAnchor,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && generation == _scrollGeneration && _resizedAgain) {
        return _restore();
      }
      _restoring = false;
      if (!mounted || generation != _scrollGeneration) return;
      scrollingItself = false;
      updateDirection();
    });
    // A jump that moves nothing asks for no frame of its own.
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  /// Sets [locateSide] from where the current line would sit at the anchor
  /// against the scroll position now; cheap, called on scroll and line change.
  /// A line that is not built lies beyond the visible range, so its side
  /// comes from its index alone.
  void updateDirection() {
    if (!paused) {
      locateSide.value = KLocateSide.none;
      return;
    }
    if (!scroll.hasClients || lineCount == 0) return;
    final index = _target;
    final object = _renderOf(index);
    if (object == null) {
      final range = listController.isAttached
          ? listController.visibleRange
          : null;
      if (range == null) return;
      if (index < range.$1) locateSide.value = KLocateSide.above;
      if (index > range.$2) locateSide.value = KLocateSide.below;
      return;
    }
    final target = _revealOffset(object);
    locateSide.value = target >= scroll.position.pixels
        ? KLocateSide.below
        : KLocateSide.above;
  }

  /// The user took over: stop auto-scroll, show the back button, start the
  /// auto-return timer when the setting asks for one.
  void takeOver() {
    _paused.value = true;
    _noteReadingLine();
    updateDirection();
    _autoReturn?.cancel();
    final delay = autoReturnDelay;
    _autoReturn = delay == null
        ? null
        : Timer(delay, () {
            _autoReturn = null;
            if (mounted) backToLine();
          });
  }

  /// Scroll listener: a scroll the view did not start itself is the user's.
  bool onScrollUpdate(ScrollUpdateNotification notification) {
    final metrics = notification.metrics;
    // On iOS a pull beyond the bottom of the page overscrolls the list.
    // The bounce back to its top continues after the finger has lifted.
    if (_pulling != null && metrics.pixels <= metrics.minScrollExtent) {
      final bouncingBack =
          notification.dragDetails == null &&
          (notification.scrollDelta ?? 0) > 0;
      if (_pulling.value || bouncingBack) return false;
    }
    final byUser = notification.dragDetails != null || !scrollingItself;
    if (notification.depth == 0 && byUser) takeOver();
    if (notification.depth == 0 && paused) updateDirection();
    return false;
  }

  /// Wheel and trackpad input, seen before the scrollable applies it (it
  /// would otherwise find a glide of ours still running).
  void onPointerInput(PointerEvent event) {
    if (event is! PointerScrollEvent && event is! PointerPanZoomUpdateEvent) {
      return;
    }
    // A glide of our own would fight the wheel: stop it first. (A drag
    // replaces the glide by itself.)
    if (scrollingItself && scroll.hasClients) {
      _scrollGeneration++;
      scrollingItself = false;
      scroll.position.hold(() {}).cancel();
    }
    takeOver();
  }

  /// Gives the view back to the song: glides to the current line.
  void backToLine() {
    _autoReturn?.cancel();
    _autoReturn = null;
    _paused.value = false;
    locateSide.value = KLocateSide.none;
    reveal(animate: true);
  }

  /// First layout and window resizes: put the line back without animation
  /// (see [keepPlaceAfterLayout]).
  void onViewportHeight(double height) {
    if (height == _viewportHeight) return;
    _viewportHeight = height;
    keepPlaceAfterLayout();
  }
}
