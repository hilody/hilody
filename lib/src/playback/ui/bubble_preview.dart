import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';

/// Tucks and wakes the floating small player from outside, so that Settings
/// can show a change on the real pill.
final bubblePillProvider = Provider((ref) => KFloatingPillController());

/// The fade the pill wears while its slider is still being dragged; null for
/// the stored one.
final bubbleFadeTryProvider = NotifierProvider<BubbleFadeTry, int?>(
  BubbleFadeTry.new,
);

class BubbleFadeTry extends Notifier<int?> {
  @override
  int? build() => null;

  void show(int? percent) {
    if (ref.mounted) state = percent;
  }
}
