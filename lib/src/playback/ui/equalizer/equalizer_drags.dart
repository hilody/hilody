import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';

/// The one gesture of the equalizer page: a band, a knob or compare. Whatever
/// else changes the equalizer cancels it first, so a half drag is never saved.
final equalizerDragsProvider = Provider.autoDispose((_) => KDragGroup());
