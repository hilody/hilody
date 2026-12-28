import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../tokens/k_motion.dart';
import '../k_floating_block.dart';
import 'k_floating_pill_face.dart';
import 'k_floating_pill_layers.dart';
import 'k_floating_pill_motion.dart';
import 'k_floating_pill_mover.dart';
import 'k_floating_pill_recognizer.dart';

part 'k_floating_pill_controller.dart';
part 'k_floating_pill_keys.dart';
part 'k_floating_pill_state.dart';

/// A small draggable pill (a round cover and up to a few 48 dp buttons) that
/// rests against the left or right edge and, left alone, tucks half of its
/// cover past that edge.
///
/// Lay it out over the whole area it may move in; only the pill itself takes
/// touches. With a [floor] from a `KFloatingFloorScope`, that area must be the
/// scope's own.
class KFloatingPill extends StatefulWidget {
  const KFloatingPill({
    super.key,
    required this.cover,
    required this.actions,
    required this.side,
    required this.height,
    required this.hideAfter,
    required this.hiddenOpacity,
    required this.onPlaced,
    required this.onCoverTap,
    required this.onCoverHold,
    required this.semanticLabel,
    required this.coverLabel,
    required this.coverHoldLabel,
    required this.tuckedLabel,
    this.controller,
    this.floor,
    this.hidden = false,
    this.instant = false,
    this.tint,
    this.onTucked,
  });

  /// The cover's colours on the pill's surface ([KFloatingBlock.tint]).
  final KFloatingTint? tint;

  /// Cut to a 48 dp circle.
  final Widget cover;

  /// Each gets 48 dp; the pill grows towards the middle of the screen.
  final List<Widget> actions;

  /// The remembered edge.
  final KPillSide side;

  /// The remembered height, from 0 (highest) to 1 (lowest) of where the pill
  /// may stand with no floor and no keyboard; values outside are held inside.
  /// Null where it was never placed: 0.72. A floor or a keyboard only moves
  /// the drawn pill, not this.
  final double? height;

  /// Quiet time before the pill tucks by itself; null for never.
  final Duration? hideAfter;

  /// Opacity of the tucked pill.
  final double hiddenOpacity;

  /// The user put the pill somewhere else: remember it. [height] is as
  /// [KFloatingPill.height].
  final void Function(KPillSide side, double height) onPlaced;
  final VoidCallback onCoverTap;
  final VoidCallback onCoverHold;

  /// Name of the whole group.
  final String semanticLabel;

  /// What a tap on the cover does.
  final String coverLabel;

  /// The screen reader action for a hold on the cover.
  final String coverHoldLabel;

  /// What a tap on the tucked pill does.
  final String tuckedLabel;

  /// Told when the pill tucks (true) and when it stands whole again; it starts
  /// whole. Never during a build.
  final ValueChanged<bool>? onTucked;

  /// For tucking and waking the pill from outside.
  final KFloatingPillController? controller;

  /// Top of what the pill must stand above.
  final ValueListenable<double?>? floor;

  /// Stays built and laid out, but unseen and out of reach of touches, focus
  /// and screen readers. It follows the floors it sees meanwhile, and keeps the
  /// last one where there is none.
  final bool hidden;

  /// [hidden] changes without a fade: something else draws the pill's cover
  /// until the frame it shows again.
  final bool instant;

  @override
  State<KFloatingPill> createState() => _KFloatingPillState();
}
