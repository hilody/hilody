import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../../../media/domain/cover_files.dart';

/// Folder of one source: `sha256(installId | account)`, the account of its
/// `sources` row (`pluginSourceAccount`). A repository plugin has none, so
/// its folder has the same name after remove + install. A file or link
/// install has its own account, so another package never meets its covers.
String coverGroupName(String installId, String? account) => sha256
    .convert(
      utf8.encode(
        '${installId.length}:$installId|'
        '${account == null ? '-' : '+$account'}',
      ),
    )
    .toString();

final RegExp _groupPattern = RegExp(r'^[0-9a-f]{64}$');

/// True for a name [coverGroupName] could have made.
bool isCoverGroupName(String name) => _groupPattern.hasMatch(name);

/// The cover key without its `/`: 34 hex characters, safe in a file name.
String flatCoverKey(String coverKey) {
  if (!isCoverKey(coverKey)) {
    throw ArgumentError.value(coverKey, 'coverKey', 'not a cover key');
  }
  return coverKey.replaceAll('/', '');
}

/// `<itemKey>.<coverKey>.<thumb|full>.jpg`. The content key is in the name,
/// so a changed image is a new path and nothing keeps showing the old one.
String coverFileName(String itemKey, String coverKey, CoverSize size) =>
    '$itemKey.${flatCoverKey(coverKey)}.${size.name}.jpg';

/// A parsed cache file name.
typedef CoverFileName = ({String itemKey, String coverKey, CoverSize size});

final RegExp _filePattern = RegExp(
  r'^([0-9a-f]{64})\.([0-9a-f]{34})\.(thumb|full)\.jpg$',
);

/// The parts of [name], or null for anything this cache did not write.
CoverFileName? parseCoverFileName(String name) {
  final m = _filePattern.firstMatch(name);
  if (m == null) return null;
  final flat = m.group(2)!;
  return (
    itemKey: m.group(1)!,
    coverKey: '${flat.substring(0, 2)}/${flat.substring(2)}',
    size: m.group(3) == 'thumb' ? CoverSize.thumb : CoverSize.full,
  );
}
