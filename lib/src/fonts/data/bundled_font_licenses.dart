import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// The licence file of each font family that ships with the app.
const Map<String, String> _licenses = {
  'Inter': 'assets/fonts/OFL.txt',
  'Nunito': 'assets/fonts/Nunito-OFL.txt',
  'JetBrains Mono': 'assets/fonts/JetBrainsMono-OFL.txt',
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
