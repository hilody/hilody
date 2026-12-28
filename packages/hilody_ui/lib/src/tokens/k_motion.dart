import 'package:flutter/widgets.dart';
import 'package:flutter/physics.dart' show SpringDescription, SpringSimulation;

/// Animation durations.
abstract final class KMotion {
  static const Duration fast = Duration(milliseconds: 150);
  static const Duration normal = Duration(milliseconds: 250);
  static const Duration slow = Duration(milliseconds: 400);

  /// The small player flying between the dock's card and the floating pill.
  static const Duration playerSwap = Duration(milliseconds: 380);

  /// The mobile dock rising back into place after a page without it.
  static const Duration dockArrive = Duration(milliseconds: 350);
  static const Curve dockArriveCurve = Curves.easeOutCubic;

  /// A detail / sub-page (`KDetailPage`) coming in and going out.
  static const Duration pageIn = Duration(milliseconds: 280);
  static const Duration pageOut = Duration(milliseconds: 240);

  /// A sub-page finishing a back swipe (leaving, or springing back to rest)
  /// after the finger lifts.
  static const Duration backSwipeSettle = Duration(milliseconds: 350);

  /// Curve of [backSwipeSettle]: fast start from the finger's speed, slow end.
  static const Curve backSwipeSettleCurve = Curves.fastEaseInToSlowEaseOut;

  /// Wait after a page opens before it scrolls to a block it was asked to
  /// show (layout and the route transition have settled).
  static const Duration focusSettle = Duration(milliseconds: 300);

  /// One pulse of a block's border after a deep link: held for the first
  /// 60 % of this time, then fades out.
  static const Duration focusPulse = Duration(milliseconds: 2000);

  /// A cover picture (blurred card background) fading in over its surface.
  static const Duration coverFade = Duration(milliseconds: 300);

  /// A line of text fading in where another one stood (the sung lyric line).
  static const Duration lineFade = Duration(milliseconds: 200);

  /// A synced line becomes current in one beat, from scroll to style.
  static const Duration lyricStep = Duration(milliseconds: 300);

  /// Exception to the default spring in 04-ui-rules.md §3.5.
  /// ScrollPosition.animateTo requires a curve, and the line style must
  /// follow the same curve to stay in sync with the scroll.
  static const Curve lyricStepCurve = Curves.easeOutCubic;

  /// Delay between consecutive items of a staggered entrance (`KFabMenu`).
  static const Duration stagger = Duration(milliseconds: 50);

  /// One full turn of a busy ring that has no progress to show.
  static const Duration busyTurn = Duration(milliseconds: 1000);

  /// Play button while a track loads: time for the disc to change from one
  /// shape to the next.
  static const Duration loadingShape = Duration(milliseconds: 650);

  /// Play button while a track loads: one slow full turn of the shapes.
  static const Duration loadingTurn = Duration(milliseconds: 4700);

  /// Play button when loading ends: the shape settles back into the circle.
  static const Duration loadingSettle = Duration(milliseconds: 200);

  /// A progress ring turning into the loading arc.
  static const Duration ringLoadingIn = Duration(milliseconds: 250);

  /// One full turn of the loading arc on a progress ring.
  static const Duration ringLoadingTurn = Duration(milliseconds: 1100);

  /// The loading arc running to the top and becoming the progress again.
  static const Duration ringLoadingOut = Duration(milliseconds: 300);

  /// The arc of the last song drawing back to the start when the song changes.
  static const Duration ringRetract = Duration(milliseconds: 200);

  /// A modal dialog scaling in (96 -> 100 %); none with reduced motion.
  static const Duration dialogIn = Duration(milliseconds: 160);

  /// Starting scale of [dialogIn] (fade + scale 96 -> 100 %).
  static const double dialogScaleBegin = 0.96;

  /// Curve of [dialogIn] (fade and scale).
  static const Curve dialogCurve = Curves.easeOutCubic;

  /// Curve of colour and opacity changes (04 §3.5: colour = emphasized,
  /// position = spring).
  static const Curve emphasized = Curves.easeInOutCubicEmphasized;

  /// Material's emphasized-decelerate curve, `cubic-bezier(.05, .7, .1, 1)`:
  /// quick start, long soft landing. For things that slide into place (the
  /// hover volume slider of the desktop header).
  static const Curve emphasizedDecelerate = Cubic(0.05, 0.7, 0.1, 1);

  /// Fade back of an icon button after a press. `KPressable` keeps its scale
  /// for cards and rows; icon buttons only change opacity.
  static const Duration press = Duration(milliseconds: 200);

  /// How long a row stays tinted after a long-press copy (`KInfoRow`); it
  /// fades in and out over [fast].
  static const Duration flash = Duration(milliseconds: 600);

  /// Fade of the row tint after a fast-scroll jump (`KFastScrollFlash`);
  /// mockup `_fast-scroll.js` `.fsrow.hit` transition 1.2 s.
  static const Duration jumpFlash = Duration(milliseconds: 1200);

  /// Curve of that fade: the mockup's CSS default `ease`.
  static const Curve jumpFlashCurve = Curves.ease;

  /// Fade of the tint on the folder a move up just left (`KFastScroller`
  /// reveal); same curve as the jump flash, held longer so the eye finds it.
  static const Duration revealFlash = Duration(milliseconds: 2400);

  /// Curve of that tint: full strength for the first [revealHold] of
  /// [revealFlash], then the jump flash's fade over the rest.
  static final Curve revealFlashCurve = Interval(
    revealHold.inMilliseconds / revealFlash.inMilliseconds,
    1,
    curve: jumpFlashCurve,
  );

  /// Held at full strength before the fade; with reduced motion the tint
  /// stands still for this long, then off.
  static const Duration revealHold = Duration(milliseconds: 1000);

  /// Quiet time after the last scroll before the fast-scroll thumb hides.
  static const Duration fastScrollHideDelay = Duration(milliseconds: 1500);

  /// Pause in typing after which the type-ahead prefix starts over.
  static const Duration typeAheadReset = Duration(seconds: 1);

  /// `KCheckMark` off -> on: disc pops in, tick draws, one pulse ring.
  static const Duration checkOn = Duration(milliseconds: 480);

  /// `KCheckMark` on -> off: tick retracts, disc shrinks. Quicker than on.
  static const Duration checkOff = Duration(milliseconds: 220);

  /// Waveform seek bar: bars growing from dots to their height, or collapsing
  /// back, in place.
  static const Duration waveformGrow = Duration(milliseconds: 600);

  /// Least time after a track change before its bars start to grow, even when
  /// the waveform is cached, so the old bars have collapsed and the change reads.
  static const Duration waveformGrowGate = Duration(milliseconds: 800);

  /// The dotted row cross-fading into the fallback seek bar (and back).
  static const Duration waveformFallbackFade = Duration(milliseconds: 200);

  /// Curve of [waveformGrow] (easeInOutQuart, as the mockup).
  static const Curve waveformGrowCurve = Curves.easeInOutQuart;

  /// Curve of a slide between sibling tabs or pages (04a: ease): the tab
  /// underline and the pager's page animation share it.
  static const Curve slide = Curves.ease;

  /// Curve of each dot rise and fall in `KStreamingDots`.
  static const Curve streamingDotsCurve = Curves.easeInOut;

  /// One full cycle of the three answering dots (`KStreamingDots`).
  static const Duration streamingDots = Duration(milliseconds: 1200);

  /// Step of a countdown label (`KActionCard`) while under an hour is left.
  static const Duration countdownTick = Duration(seconds: 1);

  /// `KMarqueeText`: wait at the start of every loop before the text moves
  /// (screens/00-marquee.md).
  static const Duration marqueeWait = Duration(seconds: 2);

  /// `KMarqueeText`: scroll speed in logical px per second.
  static const double marqueeSpeed = 35;

  /// `KMarqueeText`: logical px between the end of the text and its repeated
  /// copy (length of the motion, not a layout gap).
  static const double marqueeGap = 48;

  /// `KMarqueeText`: logical px of the edge fade (right always, left while the
  /// text start is away from the left edge).
  static const double marqueeFade = 20;

  /// [duration], or none when the platform or the app turns animations off.
  /// Flutter's implicit animations do not read `disableAnimations`.
  static Duration duration(BuildContext context, Duration duration) =>
      MediaQuery.disableAnimationsOf(context) ? Duration.zero : duration;

  /// Animation style for a route a helper opens (dialog, sheet, popover):
  /// none when the platform or the app turns animations off, else null (the
  /// route's own default). Flutter routes do not read `disableAnimations`.
  static AnimationStyle? routeAnimationStyle(BuildContext context) =>
      MediaQuery.disableAnimationsOf(context)
      ? AnimationStyle.noAnimation
      : null;

  /// Moves [controller] to [page], jumping without animation when reduced
  /// motion is active so screen code never branches on `disableAnimationsOf`.
  static Future<void> goToPage(
    BuildContext context,
    PageController controller,
    int page,
  ) {
    if (MediaQuery.disableAnimationsOf(context)) {
      controller.jumpToPage(page);
      return Future<void>.value();
    }
    return controller.animateToPage(page, duration: normal, curve: slide);
  }
}

/// Gesture thresholds and timings of `KFloatingPill`, in logical px.
abstract final class KPillFeel {
  /// Movement after which a touch is a drag, not a tap or a hold.
  static const double dragSlop = 8;

  /// Pushed this far past its resting margin, the pill tucks into the edge.
  static const double tuckPush = 24;

  /// Sideways speed (px/s) from which a flick at its own edge tucks it.
  static const double flickSpeed = 300;

  /// A throw lands where it would be this many seconds later.
  static const double throwSeconds = 0.12;

  /// Only the last part of a drag gives its release speed.
  static const Duration velocityWindow = Duration(milliseconds: 100);

  /// A finger that stood this long before lifting throws nothing.
  static const Duration stillAfter = Duration(milliseconds: 80);

  /// Hold on the cover.
  static const Duration hold = Duration(milliseconds: 500);

  /// One press of the up or down arrow.
  static const double keyStep = 32;

  /// Where a pill never placed yet stands, from the top of its range.
  static const double defaultHeight = 0.72;

  /// Opacity changes: tucking, coming back, hiding.
  static const Duration fade = Duration(milliseconds: 200);
}

/// Spring tokens (04 §3.5): snappy = select/press, gentle = sheets/pages,
/// bouncy = mini player to Now Playing.
abstract final class KSpring {
  static final SpringDescription snappy = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 700,
    ratio: 0.9,
  );
  static final SpringDescription gentle = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 300,
    ratio: 1.0,
  );
  static final SpringDescription bouncy = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 450,
    ratio: 0.72,
  );

  /// Animates [controller] to [target] with [spring] from [velocity]; jumps
  /// to [target] when the platform asks for reduced motion.
  ///
  /// Underdamped springs ([bouncy], [snappy]) overshoot [target]: the
  /// controller must be `AnimationController.unbounded` (or have bounds wider
  /// than the overshoot), or the value is clamped and the future completes
  /// early.
  static TickerFuture animateTo(
    BuildContext context,
    AnimationController controller,
    double target,
    SpringDescription spring, {
    double velocity = 0,
  }) {
    if (MediaQuery.disableAnimationsOf(context)) {
      return controller.animateTo(target, duration: Duration.zero);
    }
    return controller.animateWith(
      // Snap to the exact target when settled: a spring ends within its
      // tolerance (~0.001), and a check like `t > 0` would then stay true.
      SpringSimulation(
        spring,
        controller.value,
        target,
        velocity,
        snapToEnd: true,
      ),
    );
  }
}
