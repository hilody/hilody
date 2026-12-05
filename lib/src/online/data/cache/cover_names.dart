import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../../../media/domain/cover_files.dart';

/// Folder of one install generation: `sha256(installId | installedAt)`. A
/// plugin removed and installed again gets a new `installedAt`, so it never
/// meets the covers of its earlier life.
String coverGroupName(String installId, int installedAt) => sha256
    .convert(utf8.encode('${installId.length}:$installId|$installedAt'))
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
