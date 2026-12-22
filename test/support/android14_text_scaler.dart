import 'package:material_ui/material_ui.dart';

/// Android 14's non-linear font scaling: the 1.15, 1.3 and 2.0 tables of
/// `FontScaleConverterFactory` (Android SDK sources,
/// `android/content/res/`), linear between two points.
class Android14TextScaler extends TextScaler {
  const Android14TextScaler(this.textScaleFactor);

  @override
  final double textScaleFactor;

  static const _sp = [0.0, 8, 10, 12, 14, 18, 20, 24, 30, 100];
  static final _dp = {
    1.15: [0.0, 9.2, 11.5, 13.8, 16.4, 19.8, 21.8, 25.2, 30, 100],
    1.3: [0.0, 10.4, 13, 15.6, 18.8, 21.6, 23.6, 26.4, 30, 100],
    2.0: [0.0, 16, 20, 24, 26, 30, 34, 36, 38, 100],
  };

  @override
  double scale(double fontSize) {
    final dp = _dp[textScaleFactor]!;
    for (var i = 1; i < _sp.length; i++) {
      if (fontSize <= _sp[i]) {
        final t = (fontSize - _sp[i - 1]) / (_sp[i] - _sp[i - 1]);
        return dp[i - 1] + t * (dp[i] - dp[i - 1]);
      }
    }
    return fontSize;
  }
}
