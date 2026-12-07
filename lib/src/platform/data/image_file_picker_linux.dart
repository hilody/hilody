import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:path/path.dart' as p;

import '../domain/image_file_picker.dart';

/// Signature of file_selector's `openFile`, injectable for tests.
typedef OpenFileFn = Future<XFile?> Function({
  List<XTypeGroup> acceptedTypeGroups,
});

Future<XFile?> _defaultOpenFile({
  List<XTypeGroup> acceptedTypeGroups = const [],
}) => openFile(acceptedTypeGroups: acceptedTypeGroups);

/// [ImageFilePicker] for Linux and iOS: the system file dialog filtered to
/// images.
/// Linux returns the user's own file, iOS a copy in the app's temporary folder
/// ([copies]).
class LinuxImageFilePicker implements ImageFilePicker {
  LinuxImageFilePicker({
    this.label = 'Images',
    this.copies = false,
    OpenFileFn? openFile,
  }) : _open = openFile ?? _defaultOpenFile;

  /// Name of the filter when [pick] gets no localized one.
  final String label;

  /// The system hands out a copy, which the app must delete after use.
  final bool copies;
  final OpenFileFn _open;

  /// GTK matches extensions case-sensitively, so both cases are listed.
  static const _extensions = ['jpg', 'jpeg', 'png', 'webp'];

  @override
  Future<PickedImage?> pick({String? label}) async {
    final picked = await _open(
      acceptedTypeGroups: [
        XTypeGroup(
          label: label ?? this.label,
          extensions: [
            ..._extensions,
            ..._extensions.map((e) => e.toUpperCase()),
          ],
          mimeTypes: const ['image/jpeg', 'image/png', 'image/webp'],
          // iOS reads only these and refuses a group without them.
          uniformTypeIdentifiers: const [
            'public.jpeg',
            'public.png',
            'org.webmproject.webp',
          ],
        ),
      ],
    );
    if (picked == null) return null;
    return PickedImage(
      file: File(picked.path),
      name: p.basename(picked.path),
      temporary: copies,
    );
  }
}
