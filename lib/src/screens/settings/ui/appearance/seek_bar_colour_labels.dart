import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart' show Brightness, Color;

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../playback/domain/seek_paint.dart';

/// Name of box A or B in [mode] (Màu · Đầu / Cuối · Thấp / Cao).
String seekBoxLabel(AppLocalizations l10n, SeekPaintMode mode, bool boxB) =>
    switch ((mode, boxB)) {
      (SeekPaintMode.solid, _) => l10n.settingsSeekBarBoxColour,
      (SeekPaintMode.gradient, false) => l10n.settingsSeekBarBoxStart,
      (SeekPaintMode.gradient, true) => l10n.settingsSeekBarBoxEnd,
      (SeekPaintMode.height, false) => l10n.settingsSeekBarBoxLow,
      (SeekPaintMode.height, true) => l10n.settingsSeekBarBoxHigh,
    };

/// Title of the colour dialog opened from box A or B in [mode].
String seekBoxDialogTitle(
  AppLocalizations l10n,
  SeekPaintMode mode,
  bool boxB,
) => switch ((mode, boxB)) {
  (SeekPaintMode.solid, _) => l10n.settingsSeekBarDialogColour,
  (SeekPaintMode.gradient, false) => l10n.settingsSeekBarDialogStart,
  (SeekPaintMode.gradient, true) => l10n.settingsSeekBarDialogEnd,
  (SeekPaintMode.height, false) => l10n.settingsSeekBarDialogLow,
  (SeekPaintMode.height, true) => l10n.settingsSeekBarDialogHigh,
};

/// The line under the boxes, only while a visible box is a picked colour:
/// lighter or darker when toning changed one of them, else the general one.
/// A box hidden by the fill style does not count.
String? seekColourNote(
  AppLocalizations l10n,
  SeekPaint paint,
  Brightness brightness,
) {
  final visible = [paint.a, if (paint.mode != SeekPaintMode.solid) paint.b];
  final custom = visible.whereType<SeekBoxCustom>().toList();
  if (custom.isEmpty) return null;
  final changed = custom.any(
    (c) => seekToneOf(Color(c.argb), brightness).toARGB32() != c.argb,
  );
  if (!changed) return l10n.settingsSeekBarColourNoteTheme;
  return brightness == Brightness.dark
      ? l10n.settingsSeekBarColourNoteLighter
      : l10n.settingsSeekBarColourNoteDarker;
}

/// The words of the colour dialog.
KColorPickerLabels seekColourPickerLabels(AppLocalizations l10n) =>
    KColorPickerLabels(
      suggestions: l10n.settingsColourPickerSuggestions,
      app: l10n.settingsColourPickerApp,
      cover: l10n.settingsColourPickerCover,
      wheel: l10n.settingsColourPickerWheel,
      code: l10n.settingsColourPickerCode,
      codeIncomplete: l10n.settingsColourPickerCodeIncomplete,
      cancel: l10n.settingsColourPickerCancel,
      choose: l10n.settingsColourPickerChoose,
    );
