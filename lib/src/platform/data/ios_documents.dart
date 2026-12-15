import 'dart:io';

import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../foundation/path/posix_path.dart';

final _log = Logger('platform.ios_documents');

/// Name of the note written by [ensureDocumentsVisible].
const String documentsNoteName = 'Copy music here.txt';

const String _note = '''
Copy your music into this folder (subfolders are fine), then open Hilody.
Deleting the Hilody app also deletes the music in this folder.

Chép nhạc vào thư mục này (có thể chia thư mục con), rồi mở Hilody.
Xoá app Hilody sẽ xoá luôn nhạc trong thư mục này.
''';

/// `Documents` of any install of an iOS app. The id in the path can change
/// when the app is updated, and both `/var` and `/private/var` (its target)
/// are in use. The innermost match counts: an app that hosts others
/// (LiveContainer) keeps their folders inside its own `Documents`.
final RegExp _documents = RegExp(
  '^/.*/Data/Application/[0-9A-Fa-f-]{36}/Documents(?=/|\$)',
);

/// The `Documents` folder that holds [path] (or is it), of this or an earlier
/// install; null for any other path.
String? iosDocumentsOf(String path) => _documents.firstMatch(path)?.group(0);

/// The app's `Documents` folder with links resolved: the form music folders
/// are stored in. It is the only folder on iOS the user can copy music into.
Future<String> iosDocumentsPath() async {
  final dir = await getApplicationDocumentsDirectory();
  await dir.create(recursive: true);
  return dir.resolveSymbolicLinks();
}

/// The app id in [path], a `Documents` folder found by [iosDocumentsOf].
String iosContainerId(String path) => p.basename(p.dirname(path));

/// Puts a short note into the `Documents` folder when it shows nothing: the Files app
/// hides the folder of an app until it holds a file, so without it there is
/// nowhere to copy the first song to. A failure is logged.
Future<void> ensureDocumentsVisible(
  Future<String> Function() documentsPath,
) async {
  try {
    final documents = Directory(await documentsPath());
    final visible = await documents
        .list(followLinks: false)
        .any((e) => !p.basename(e.path).startsWith('.'));
    if (visible) return;
    await File(p.join(documents.path, documentsNoteName)).writeAsString(_note);
  } on Object catch (e, st) {
    _log.warning('could not write the note into Documents', e, st);
  }
}

/// Rebase a path from an earlier container onto the current Documents.
String relocateIosDocument(String path, String documents) {
  if (isPathInside(path, documents)) return path;
  final old = iosDocumentsOf(path);
  return old == null ? path : '$documents${path.substring(old.length)}';
}
