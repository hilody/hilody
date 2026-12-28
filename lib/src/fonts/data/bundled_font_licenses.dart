import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// The licence file of each font family that ships with the app.
const Map<String, String> _licenses = {
  'Inter': 'assets/fonts/OFL.txt',
  'Nunito': 'assets/fonts/Nunito-OFL.txt',
  'JetBrains Mono': 'assets/fonts/JetBrainsMono-OFL.txt',
  'VT323': 'assets/fonts/VT323-OFL.txt',
  'Xanh Mono': 'assets/fonts/XanhMono-OFL.txt',
  'Hilody Slab Mono': 'assets/fonts/HilodySlabMono-OFL.txt',
  'M PLUS 1 Code': 'assets/fonts/MPLUS1Code-OFL.txt',
  'Alegreya': 'assets/fonts/Alegreya-OFL.txt',
  'Itim': 'assets/fonts/Itim-OFL.txt',
  // Icons, not text: the Telegram logo of hilody_ui.
  'Phosphor Icons': 'packages/hilody_ui/fonts/Phosphor-LICENSE.txt',
};

/// Adds them to the licenses page; the files are read when it opens.
void registerBundledFontLicenses() {
  LicenseRegistry.addLicense(() async* {
    for (final MapEntry(key: family, value: asset) in _licenses.entries) {
      yield LicenseEntryWithLineBreaks([
        family,
      ], await rootBundle.loadString(asset));
    }
  });
}
