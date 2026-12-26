import 'dart:typed_data';

import 'package:archive/archive.dart';

/// Fixed entry timestamp (2025-01-01 00:00:00 UTC) so preview zip exports are
/// byte-for-byte deterministic across runs.
const int skinPreviewZipTimestamp = 1735689600;

/// Archive path of the [theme] preview of [part] inside the exported zip.
String skinPreviewZipPath(String part, String theme) =>
    'preview/$part-$theme.png';

/// Archive path of the light-theme seekbar preview inside the exported zip.
const String skinPreviewZipLightPath = 'preview/seekbar-light.png';

/// Archive path of the dark-theme seekbar preview inside the exported zip.
const String skinPreviewZipDarkPath = 'preview/seekbar-dark.png';

final RegExp _unsafeSlugChars = RegExp(r'[^a-zA-Z0-9_-]+');
final RegExp _edgeTrimChars = RegExp(r'^[-_]+|[-_]+$');

/// Suggested `.zip` file name for a skin's exported preview images:
/// `<safe-id>-preview.zip`, falling back to `skin-preview.zip`.
String suggestedSkinPreviewZipName(String? skinId) {
  final raw = (skinId ?? '').trim();
  final cleaned = raw
      .replaceAll(_unsafeSlugChars, '-')
      .replaceAll(_edgeTrimChars, '');
  final stem = cleaned.isEmpty ? 'skin' : cleaned;
  return '$stem-preview.zip';
}

/// Packs the light and dark pictures of each of [parts] into a deterministic
/// zip archive matching the skin folder layout (`preview/<part>-light.png` and
/// `preview/<part>-dark.png`).
///
/// Normalizes the DOS time/date header fields to UTC so output bytes are
/// identical across all local time zones while keeping the fixed UTC epoch in
/// extended timestamp metadata.
Uint8List buildSkinPreviewZip(
  Map<String, ({Uint8List light, Uint8List dark})> parts,
) {
  final archive = Archive();
  for (final MapEntry(key: part, value: pair) in parts.entries) {
    for (final (theme, bytes) in [('light', pair.light), ('dark', pair.dark)]) {
      final file = ArchiveFile.bytes(skinPreviewZipPath(part, theme), bytes)
        ..lastModTime = skinPreviewZipTimestamp
        ..creationTime = skinPreviewZipTimestamp;
      archive.add(file);
    }
  }
  final utcModified = DateTime.fromMillisecondsSinceEpoch(
    skinPreviewZipTimestamp * 1000,
    isUtc: true,
  );
  final raw = Uint8List.fromList(
    ZipEncoder().encodeBytes(archive, modified: utcModified),
  );
  return normalizeZipDosTimestamp(raw, utcModified);
}

/// Rewrites DOS time and date fields in every Local File Header and Central
/// Directory Header of [zipBytes] to [utcTime] (interpreted in UTC), returning
/// normalized bytes without altering payloads or extended timestamp fields.
Uint8List normalizeZipDosTimestamp(Uint8List zipBytes, DateTime utcTime) {
  final t = utcTime.toUtc();
  final year = t.year.clamp(1980, 2107);
  final dosTime =
      ((t.hour & 0x1f) << 11) |
      ((t.minute & 0x3f) << 5) |
      ((t.second ~/ 2) & 0x1f);
  final dosDate =
      (((year - 1980) & 0x7f) << 9) | ((t.month & 0x0f) << 5) | (t.day & 0x1f);

  final out = Uint8List.fromList(zipBytes);
  final data = ByteData.sublistView(out);
  var offset = 0;
  while (offset + 4 <= out.length) {
    final sig = data.getUint32(offset, Endian.little);
    if (sig == 0x04034b50) {
      // Local File Header (30 bytes fixed).
      if (offset + 30 > out.length) break;
      data.setUint16(offset + 10, dosTime, Endian.little);
      data.setUint16(offset + 12, dosDate, Endian.little);
      final compressedSize = data.getUint32(offset + 18, Endian.little);
      final nameLen = data.getUint16(offset + 26, Endian.little);
      final extraLen = data.getUint16(offset + 28, Endian.little);
      offset += 30 + nameLen + extraLen + compressedSize;
    } else if (sig == 0x02014b50) {
      // Central Directory File Header (46 bytes fixed).
      if (offset + 46 > out.length) break;
      data.setUint16(offset + 12, dosTime, Endian.little);
      data.setUint16(offset + 14, dosDate, Endian.little);
      final nameLen = data.getUint16(offset + 28, Endian.little);
      final extraLen = data.getUint16(offset + 30, Endian.little);
      final commentLen = data.getUint16(offset + 32, Endian.little);
      offset += 46 + nameLen + extraLen + commentLen;
    } else {
      break;
    }
  }
  return out;
}
