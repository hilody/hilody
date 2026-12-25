import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Whether an operating system name (`Platform.operatingSystem`) has the
/// in-app web page.
@visibleForTesting
bool webViewSupportedOn(String operatingSystem) =>
    operatingSystem == 'android' || operatingSystem == 'ios';

/// Whether the running platform has the in-app web page. Tests override it.
final webViewSupportedProvider = Provider<bool>(
  (ref) => webViewSupportedOn(Platform.operatingSystem),
);
