import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Whether the cover of the phone's Now Playing is turned to its lyrics side.
/// Kept over song changes, not over restarts.
final lyricsCoverSideProvider = NotifierProvider<LyricsCoverSide, bool>(
  LyricsCoverSide.new,
);

class LyricsCoverSide extends Notifier<bool> {
  @override
  bool build() => false;

  void turn() => state = !state;
}
