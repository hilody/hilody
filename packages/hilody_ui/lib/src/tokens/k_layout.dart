import 'package:flutter/widgets.dart';

import '../layout/form_factor.dart';
import '../layout/large_text.dart';

/// Page and container sizes.
abstract final class KLayout {
  static const double gutterMobile = 16;
  static const double gutterDesktop = 24;

  /// Side gutter of a page on the current shell.
  static double gutterOf(BuildContext context) =>
      FormFactor.of(context) == FormFactor.desktop
      ? gutterDesktop
      : gutterMobile;

  /// Floating bottom bar (`KBottomBar`): height of the bar, size of the
  /// selected pill (a stadium: its radius is half its height). Buttons share
  /// the bar width; a pill never outgrows its button.
  static const double bottomBar = 60;
  static const double bottomBarPadding = 6;
  static const double bottomBarPillWidth = 60;

  /// Least gap between a pill and its button's edge, so a narrow pill never
  /// touches its neighbour or the bar edge.
  static const double bottomBarPillGap = 2;
  static const double bottomBarPillHeight = 48;

  /// Max width of reading content and of settings pages.
  static const double readable = 720;
  static const double settings = 720;

  /// Settings page with a card grid (the seek bar styles), wider than the rest.
  static const double settingsWide = 760;
  static const double dialog = 440;

  /// Wide dialog / overlay box: custom cover picker, song info, full lyrics.
  static const double dialogWide = 620;
  static const double sheet = 640;

  /// Max width of the "Sắp xếp theo" box (`KSortDialog`), centred on both shells.
  static const double sortDialog = 400;

  /// Sort dropdown (`showKSortPopover`): width follows the content between
  /// these two, height stops at [dropdownMaxHeight] (or 70 % of a short screen).
  static const double dropdownMinWidth = 160;
  static const double dropdownMaxWidth = 280;
  static const double dropdownMaxHeight = 360;

  /// Anchored desktop `SelectionPicker` panel: width follows the content
  /// between these two.
  static const double anchoredPickerMinWidth = 200;
  static const double anchoredPickerMaxWidth = 360;

  /// Dropdown item row (dense `SelectionRow`), both shells: the hit area is
  /// [dropdownRowHeight] tall, the visible tint / hover / focus shape is
  /// [dropdownRowVisible] tall and centred (a transparent band above and below
  /// still takes taps). Rows grow with large text.
  static const double dropdownRowHeight = 40;
  static const double dropdownRowVisible = 36;

  /// Width of one card of a sideways shelf (`KShelf`, `KShelfBlock`, and the
  /// grey placeholders of a loading shelf): one width for every shelf of a shell.
  static const double shelfCardMobile = 128;
  static const double shelfCardDesktop = 150;

  /// How much wider a `KGridCard` (shelf or grid) is from `kBigTextScale`.
  static const double bigTextCardFactor = 1.25;

  /// [shelfCardMobile] or [shelfCardDesktop] for [shell], times
  /// [bigTextCardFactor] when [scaler] is big.
  static double shelfCard(
    FormFactor shell, [
    TextScaler scaler = TextScaler.noScaling,
  ]) =>
      (isBigText(scaler) ? bigTextCardFactor : 1) *
      switch (shell) {
        FormFactor.mobile => shelfCardMobile,
        FormFactor.desktop => shelfCardDesktop,
      };

  /// Height of a compact text button placed inside content (e.g. "Xem thêm").
  static const double compactButton = 36;

  /// Minimum touch target of rows, text buttons, chips and headers: 48 on
  /// touch, 40 with a mouse. Icon buttons are exempt: they are the icon plus
  /// their own padding (`KIconButton`), and header heights stay on this value.
  static const double minTarget = 48;

  /// Distance from the screen edge to the box of the outer button in the
  /// header of a mobile full-screen page. With the 8 dp padding of a
  /// `KIconButton` the icon starts 24 from the edge, left and right alike.
  static const double mobileHeaderEdge = 16;
  static const double minTargetDesktop = 40;
}

/// Width thresholds. The only place width literals live.
abstract final class KBreakpoints {
  /// At or above: desktop form factor.
  static const double desktop = 1200;

  /// Width threshold for the mobile dock bar, preview split layout, and
  /// `showKOverlayPage` (full-screen page below, centred box from here up).
  static const double compactSheet = 600;

  /// A phone on its side is lower than this (see `isLowLandscape`).
  static const double lowHeight = 500;
}
