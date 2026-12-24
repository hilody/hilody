import 'package:material_ui/material_ui.dart';

/// Every focus node the sleep timer modal moves focus to by itself: the first
/// control of each screen, and the pairs a focused button hands focus to when
/// it turns off. Owned by the modal, so a screen switch can aim at a control of
/// the screen that has just been built.
class SleepTimerFocus {
  /// The "45 phút" tile of the first screen.
  final tile45 = FocusNode(debugLabel: 'sleep tile 45');

  /// The "Tuỳ chỉnh…" tile of the first screen.
  final customTile = FocusNode(debugLabel: 'sleep custom tile');

  /// Wraps the "Vào lúc…" row of the first screen; [focusAtTime] gives focus
  /// to the button inside it.
  final atTime = FocusNode(
    debugLabel: 'sleep at time',
    canRequestFocus: false,
    skipTraversal: true,
  );

  /// Wraps the "Sau số bài…" row of the first screen; [focusAfterTracks] gives
  /// focus to the button inside it.
  final afterTracks = FocusNode(
    debugLabel: 'sleep after tracks',
    canRequestFocus: false,
    skipTraversal: true,
  );

  /// Wraps the "Đang chạy" card of the first screen; [focusRunningCard] gives
  /// focus to the button inside it.
  final runningCard = FocusNode(
    debugLabel: 'sleep running card',
    canRequestFocus: false,
    skipTraversal: true,
  );

  /// The big number of the custom screen and its − / + buttons.
  final number = FocusNode(debugLabel: 'sleep number');
  final customMinus = FocusNode(debugLabel: 'sleep custom minus');
  final customPlus = FocusNode(debugLabel: 'sleep custom plus');

  /// Running screen: −5 / −1 and +5 / +1 (one pair is built at a time), the
  /// pause / resume button (one node for both looks), Tắt and Đổi….
  final minus = FocusNode(debugLabel: 'sleep minus');
  final plus = FocusNode(debugLabel: 'sleep plus');
  final pause = FocusNode(debugLabel: 'sleep pause');
  final off = FocusNode(debugLabel: 'sleep off');
  final change = FocusNode(debugLabel: 'sleep change');

  /// Gives focus to the button inside the "Đang chạy" card, if it is built.
  bool focusRunningCard() => _focusFirstDescendant(runningCard);

  /// Gives focus to the button inside the "Vào lúc…" row, if it is built.
  bool focusAtTime() => _focusFirstDescendant(atTime);

  /// Gives focus to the button inside the "Sau số bài…" row, if it is built.
  bool focusAfterTracks() => _focusFirstDescendant(afterTracks);

  static bool _focusFirstDescendant(FocusNode scope) {
    for (final node in scope.traversalDescendants) {
      if (node.canRequestFocus) {
        node.requestFocus();
        return true;
      }
    }
    return false;
  }

  void dispose() {
    for (final node in [
      tile45,
      customTile,
      atTime,
      afterTracks,
      runningCard,
      number,
      customMinus,
      customPlus,
      minus,
      plus,
      pause,
      off,
      change,
    ]) {
      node.dispose();
    }
  }
}
