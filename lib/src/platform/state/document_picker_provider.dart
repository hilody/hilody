import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/document_picker_android.dart';
import '../data/document_picker_ios.dart';
import '../data/document_picker_linux.dart';
import '../data/document_picker_unsupported.dart';
import '../domain/document_picker.dart';

/// True where a real [DocumentPicker] exists. The provider and every
/// feature gate (e.g. M3U import / export) use this one answer.
bool get documentPickerSupported =>
    Platform.isLinux || Platform.isAndroid || Platform.isIOS;

/// Provider wrapper around [documentPickerSupported] so widget tests can
/// override platform support cleanly.
final documentPickerSupportedProvider = Provider<bool>(
  (ref) => documentPickerSupported,
);

/// Document picker of the running platform. Tests override it.
final documentPickerProvider = Provider<DocumentPicker>((ref) {
  if (Platform.isLinux) return LinuxDocumentPicker();
  if (Platform.isIOS) return IosDocumentPicker();
  if (Platform.isAndroid) return AndroidDocumentPicker();
  return const UnsupportedDocumentPicker();
});
