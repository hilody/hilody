import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/link_opener_android.dart';
import '../data/link_opener_linux.dart';
import '../data/link_opener_unsupported.dart';
import '../domain/link_opener.dart';

/// Link opener of the running platform. Tests override it.
final linkOpenerProvider = Provider<LinkOpener>((ref) {
  if (Platform.isLinux) return LinuxLinkOpener();
  if (Platform.isAndroid) return AndroidLinkOpener();
  return const UnsupportedLinkOpener();
});
