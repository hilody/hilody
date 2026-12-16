import 'package:material_ui/material_ui.dart';

import 'k_fast_scroll_target.dart';
import 'k_fast_scroller_config.dart';

/// Where the list is and how to move it by row or group: the part of a
/// [KFastScroller] that both shells share. Reads the current configuration on
/// every call, so a rebuild with new sections or targets is picked up.
class KFastScrollNav {
  KFastScrollNav(this._config);

  final KFastScrollerConfig Function() _config;

  KFastScrollerConfig get config => _config();

  ScrollPosition? get position {
    final c = config.controller;
    return c.positions.length == 1 ? c.position : null;
  }

  /// Global index of the row at the top of the viewport; null before layout.
  int? topIndex() {
    final p = position;
    if (p == null || !p.hasContentDimensions) return null;
    return config.targets.indexAt(p.pixels, p.maxScrollExtent);
  }

  /// Label of the group [delta] groups after the one at the top.
  String? labelAt(int delta) {
    final s = config.sections;
    final at = topIndex();
    if (s == null || at == null) return null;
    final i = s.sectionIndexAt(at) + delta;
    return i < 0 || i >= s.sections.length ? null : s.sections[i].label;
  }

  /// Scrolls so global row [index] is at the top; false when it cannot.
  bool jumpToIndex(int index) {
    final p = position;
    if (p == null || !p.hasContentDimensions) return false;
    final to = config.targets.offsetOf(index, p.maxScrollExtent);
    if (to == null) return false;
    config.controller.jumpTo(to);
    return true;
  }

  /// Scrolls to the first row of group [index]; returns that row or null.
  int? jumpToSection(int index) {
    final s = config.sections;
    if (s == null || index < 0 || index >= s.sections.length) return null;
    final first = s.sections[index].firstIndex;
    return jumpToIndex(first) ? first : null;
  }

  /// Jumps to the group [delta] groups from the one at the top.
  void step(int delta) {
    final s = config.sections;
    final top = topIndex();
    if (s != null && top != null) jumpToSection(s.sectionIndexAt(top) + delta);
  }

  /// Top and height of global row [index] in the scroll view's viewport.
  KFastScrollRect? rowRect(int index) {
    final p = position;
    final r = config.targets.rowRectOf(index);
    if (r == null || p == null) return null;
    return (
      top: r.top - p.pixels,
      height: r.height,
      left: r.left,
      width: r.width,
    );
  }
}
