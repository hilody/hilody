import 'package:material_color_utilities/material_color_utilities.dart'
    show Hct;
import 'package:material_ui/material_ui.dart';

/// The two colours of a seek look: the played colour [a] and, for gradient
/// and height modes, the other end [b]. Equal for a solid colour.
class KSeekColors {
  const KSeekColors({required this.a, required this.b});

  final Color a;
  final Color b;

  @override
  bool operator ==(Object other) =>
      other is KSeekColors && other.a == a && other.b == b;

  @override
  int get hashCode => Object.hash(a, b);
}

/// The colours a painter draws with: [colors] when set, else the theme's
/// `primary` / `tertiary` (the default look).
KSeekColors resolveSeekColors(KSeekColors? colors, ColorScheme scheme) =>
    colors ?? KSeekColors(a: scheme.primary, b: scheme.tertiary);

const int _toneMemoLimit = 32;
final Map<(int, Brightness), Color> _toneMemo = {};

/// [c] with its hue and chroma kept and its tone set for the surface of
/// [brightness] (40 on light, 80 on dark), so any picked colour reads on it.
Color seekToneOf(Color c, Brightness brightness) {
  final key = (c.toARGB32(), brightness);
  final hit = _toneMemo[key];
  if (hit != null) return hit;
  final hct = Hct.fromInt(c.toARGB32());
  final toned = Color(
    Hct.from(
      hct.hue,
      hct.chroma,
      brightness == Brightness.light ? 40 : 80,
    ).toInt(),
  );
  if (_toneMemo.length >= _toneMemoLimit) {
    _toneMemo.remove(_toneMemo.keys.first);
  }
  return _toneMemo[key] = toned;
}
