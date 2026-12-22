import 'package:flex_color_picker/flex_color_picker.dart'
    show ColorPicker, ColorPickerCopyPasteBehavior, ColorPickerType;
import 'package:material_ui/material_ui.dart';

import '../../tokens/k_space.dart';
import '../k_modal_surface.dart';
import '../k_modal_title.dart';
import '../picker_frame.dart';
import 'k_color_choice.dart';
import 'k_color_picker_tile.dart';
import 'k_hex_color_field.dart';

/// Words of the colour dialog, from the app's translations.
class KColorPickerLabels {
  const KColorPickerLabels({
    required this.suggestions,
    required this.app,
    required this.cover,
    required this.wallpaper,
    required this.wheel,
    required this.code,
    required this.codeIncomplete,
    required this.cancel,
    required this.choose,
  });

  /// "Gợi ý": heading of the row of tiles.
  final String suggestions;

  /// "Màu app": the first tile, when the place has an app colour.
  final String app;

  /// "Bìa": the tiles taken from the cover.
  final String cover;

  /// "Hình nền": the tile of the system wallpaper colour.
  final String wallpaper;

  /// Name of the hue ring and the saturation / value square, for screen
  /// readers.
  final String wheel;

  /// "Mã màu": label of the code field.
  final String code;

  /// "Mã chưa đủ 6 ký tự: màu chưa đổi."
  final String codeIncomplete;

  /// "Huỷ".
  final String cancel;

  /// "Chọn".
  final String choose;
}

/// The one "pick a colour" dialog of the app, centred on both shells.
///
/// Top to bottom: a row of suggestions (the first tile is "Màu app" when
/// [appColor] is given, then [suggestions], then [wallpaperColor]; no row when
/// there is none), a hue ring with a saturation /
/// value square (`flex_color_picker`, wheel only), the code field and
/// Huỷ / Chọn. Nothing is saved before Chọn (or Enter in a full code): Huỷ,
/// Esc, Back and a tap outside return null.
///
/// Returns [KColorChoice.app] when the "Màu app" tile is chosen, else
/// [KColorChoice.custom] with the colour (opaque). [initial] is where the
/// wheel starts; with [followsApp] the "Màu app" tile starts chosen (then
/// [initial] should be [appColor]). [toned] gives the colour as the place will
/// draw it (for the dot of the code field); omit it when the place draws the
/// colour as it is.
///
/// The wheel cannot be driven from the keyboard: on desktop use the tiles and
/// the code field.
Future<KColorChoice?> showKColorPicker(
  BuildContext context, {
  required String title,
  required Color initial,
  Color? appColor,
  String? appLabel,
  bool followsApp = false,
  List<Color> suggestions = const [],
  Color? wallpaperColor,
  Color Function(Color)? toned,
  required KColorPickerLabels labels,
}) {
  assert(
    !followsApp || appColor != null,
    'followsApp needs an appColor to follow',
  );
  return kShowDialogCard<KColorChoice>(
    context,
    maxWidth: _dialogWidth,
    builder: (context) => _ColorPickerDialog(
      title: title,
      initial: initial,
      appColor: appColor,
      appLabel: appLabel ?? labels.app,
      followsApp: followsApp,
      suggestions: suggestions,
      wallpaperColor: wallpaperColor,
      toned: toned,
      labels: labels,
    ),
  );
}

const double _dialogWidth = 328;
const double _wheelSize = 220;
const double _wheelRing = 22;

class _ColorPickerDialog extends StatefulWidget {
  const _ColorPickerDialog({
    required this.title,
    required this.initial,
    required this.appColor,
    required this.appLabel,
    required this.followsApp,
    required this.suggestions,
    required this.wallpaperColor,
    required this.toned,
    required this.labels,
  });

  final String title;
  final Color initial;
  final Color? appColor;
  final String appLabel;
  final bool followsApp;
  final List<Color> suggestions;
  final Color? wallpaperColor;
  final Color Function(Color)? toned;
  final KColorPickerLabels labels;

  @override
  State<_ColorPickerDialog> createState() => _ColorPickerDialogState();
}

class _ColorPickerDialogState extends State<_ColorPickerDialog> {
  late Color _draft = _opaque(widget.initial);
  late bool _app = widget.followsApp;

  static Color _opaque(Color c) => c.withAlpha(0xFF);

  void _setCustom(Color c) => setState(() {
    _draft = _opaque(c);
    _app = false;
  });

  void _chooseApp() => setState(() {
    _draft = _opaque(widget.appColor!);
    _app = true;
  });

  void _done() =>
      Navigator.of(context)
          .pop(_app ? const KColorChoice.app() : KColorChoice.custom(_draft));

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final labels = widget.labels;
    final appColor = widget.appColor;
    final wallpaper = widget.wallpaperColor;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        KSpace.x6,
        KSpace.x6,
        KSpace.x6,
        KSpace.x3,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: kModalTitleRow(
              context,
              Text(
                widget.title,
                style: pickerTitleStyle(text)
                    ?.copyWith(color: scheme.onSurface),
              ),
            ),
          ),
          const SizedBox(height: KSpace.x3),
          Flexible(
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (appColor != null ||
                      widget.suggestions.isNotEmpty ||
                      wallpaper != null) ...[
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: KSpace.x3,
                      runSpacing: KSpace.x1,
                      children: [
                        Text(
                          labels.suggestions,
                          style: text.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                        if (appColor != null)
                          KColorPickerTileGroup(
                            caption: labels.app,
                            tiles: [
                              KColorPickerTile(
                                color: appColor,
                                semanticLabel: widget.appLabel,
                                selected: _app,
                                isApp: true,
                                onTap: _chooseApp,
                              ),
                            ],
                          ),
                        if (widget.suggestions.isNotEmpty)
                          KColorPickerTileGroup(
                            caption: labels.cover,
                            tiles: [
                              for (final c in widget.suggestions)
                                KColorPickerTile(
                                  color: c,
                                  semanticLabel:
                                      '${labels.cover} ${hexCodeOf(c)}',
                                  selected: !_app && _opaque(c) == _draft,
                                  onTap: () => _setCustom(c),
                                ),
                            ],
                          ),
                        if (wallpaper != null)
                          KColorPickerTileGroup(
                            caption: labels.wallpaper,
                            tiles: [
                              KColorPickerTile(
                                color: wallpaper,
                                semanticLabel:
                                    '${labels.wallpaper} ${hexCodeOf(wallpaper)}',
                                selected: !_app && _opaque(wallpaper) == _draft,
                                onTap: () => _setCustom(wallpaper),
                              ),
                            ],
                          ),
                      ],
                    ),
                    const SizedBox(height: KSpace.x3),
                  ],
                  Semantics(
                    label: labels.wheel,
                    child: Center(
                      child: SizedBox.square(
                        dimension: _wheelSize,
                        child: _Wheel(color: _draft, onChanged: _setCustom),
                      ),
                    ),
                  ),
                  const SizedBox(height: KSpace.x3),
                  KHexColorField(
                    value: _draft,
                    // An app colour is drawn as it is; only a picked one is toned.
                    dot: _app
                        ? widget.appColor!
                        : (widget.toned?.call(_draft) ?? _draft),
                    onChanged: _setCustom,
                    onSubmitted: _done,
                    label: labels.code,
                    incompleteMessage: labels.codeIncomplete,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: KSpace.x2),
          // One button per line when large text does not fit side by side.
          OverflowBar(
            alignment: MainAxisAlignment.end,
            overflowAlignment: OverflowBarAlignment.end,
            spacing: KSpace.x2,
            children: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: Text(labels.cancel),
              ),
              TextButton(onPressed: _done, child: Text(labels.choose)),
            ],
          ),
        ],
      ),
    );
  }
}

/// The package's wheel with everything else switched off: no swatch pickers,
/// no shades, no opacity, no names or code, no copy / paste.
class _Wheel extends StatelessWidget {
  const _Wheel({required this.color, required this.onChanged});

  final Color color;
  final ValueChanged<Color> onChanged;

  @override
  Widget build(BuildContext context) {
    // The wheel is not keyboard operable: nothing inside it may take focus
    // (it would pull it from the code field and add dead Tab stops).
    return ExcludeFocus(
      child: ColorPicker(
        color: color,
        onColorChanged: onChanged,
        pickersEnabled: const {
          ColorPickerType.both: false,
          ColorPickerType.primary: false,
          ColorPickerType.accent: false,
          ColorPickerType.bw: false,
          ColorPickerType.custom: false,
          ColorPickerType.customSecondary: false,
          ColorPickerType.wheel: true,
        },
        enableShadesSelection: false,
        enableOpacity: false,
        showColorName: false,
        showMaterialName: false,
        showColorCode: false,
        copyPasteBehavior: const ColorPickerCopyPasteBehavior(
          ctrlC: false,
          ctrlV: false,
          autoFocus: false,
        ),
        mainAxisSize: MainAxisSize.min,
        padding: EdgeInsets.zero,
        columnSpacing: 0,
        wheelDiameter: _wheelSize,
        wheelWidth: _wheelRing,
      ),
    );
  }
}
