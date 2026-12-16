import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'sound_body.dart';
import 'sound_density.dart';
import 'sound_output_section.dart';

/// Width of the sound panel; wider from 200 % text, where the rows grow.
const double soundPanelWidth = 320;
const double soundPanelWidthLarge = 360;

/// Opens the sound panel of the desktop header under [anchor] (the volume
/// button or the speed pill), left edges aligned. It never moves up over its
/// own button: when the window is short the content scrolls instead. Esc, a
/// tap outside or the button again close it.
///
/// [viaKeyboard] says the button was activated with a key: the volume slider
/// then takes focus with its ring shown. Opened by the mouse nothing is
/// focused, so no ring shows and Esc still reaches the route. When the panel
/// closes, [returnFocus] gets focus again if it is still in the tree, except
/// after the ReplayGain line took the user to the settings.
Future<void> showSoundPanel(
  BuildContext context, {
  required Rect anchor,
  FocusNode? returnFocus,
  FocusNode? fallbackFocus,
  required bool viaKeyboard,
  Widget output = const SoundOutputSection(),
}) async {
  var left = false;
  await showKAnchoredPanel<void>(
    context,
    anchor: anchor,
    stayBelow: true,
    builder: (context) => SizedBox(
      width: isLargeText(context) ? soundPanelWidthLarge : soundPanelWidth,
      child: Focus(
        autofocus: !viaKeyboard,
        skipTraversal: true,
        child: SoundBody(
          output: output,
          density: SoundDensity.panel,
          volumeAutofocus: viaKeyboard,
          onLeave: () => left = true,
        ),
      ),
    ),
  );
  if (left) return;
  // After the route's own focus handling has run.
  WidgetsBinding.instance.addPostFrameCallback((_) {
    // The speed pill may have disappeared while the panel was open.
    final node = returnFocus?.parent == null ? fallbackFocus : returnFocus;
    if (node != null &&
        node.context != null &&
        node.parent != null &&
        node.canRequestFocus) {
      node.requestFocus();
    }
  });
}
