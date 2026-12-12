import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../state/volume_controls_view.dart';

/// The speaker icon for a volume: off when muted or at 0, one wave under half,
/// full from half up; the plain speaker while the level is not known yet. The
/// one place that decides it.
IconData volumeIconFor(VolumeView view) {
  if (!view.known) return KIcons.volume;
  if (view.muted || view.percent == 0) return KIcons.volumeOff;
  return view.percent < 50 ? KIcons.volumeLow : KIcons.volume;
}
