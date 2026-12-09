import 'package:flutter/widgets.dart' show FocusNode;
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Whether the mobile push sidebar is open.
class MobileSidebarOpen extends Notifier<bool> {
  FocusNode? _openedFrom;
  int _openings = 0;

  @override
  bool build() => false;

  /// The button that opened the sidebar last, where focus can go back to when
  /// something opened from the sidebar closes. Several root pages are alive at
  /// once and each has its own button, so the one pressed says who it is.
  FocusNode? get openedFrom => _openedFrom;

  /// How many times it has opened: a new sidebar starts at the top, also when
  /// it opens again while the old one is still sliding away.
  int get openings => _openings;

  void open({FocusNode? from}) {
    if (state) return;
    _openedFrom = from;
    _openings++;
    state = true;
  }

  void close() => state = false;
}

final mobileSidebarOpenProvider = NotifierProvider<MobileSidebarOpen, bool>(
  MobileSidebarOpen.new,
);
