import 'dart:isolate';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import '../../../foundation/undo_break.dart';
import 'capped_output.dart';
import 'icon_check.dart';
import 'package_limits.dart';
import 'package_problem.dart';
import 'zip_directory_scan.dart';
import 'zip_entry_names.dart';

// `src/<name>.js`, flat; the whole file name is restricted.
final _scriptPath = RegExp(r'^src/([A-Za-z0-9_.-]+\.js)$');

/// The header of an `assets/<name>` or preview entry. Reading the zip does not
/// inflate it: only [inflate] does, and only a skin package asks for that.
class ZipAssetEntry {
  const ZipAssetEntry._(this.path, this._header);

  /// Package path, `assets/<name>`.
  final String path;
  final ZipFileHeader _header;

  /// Size the header declares.
  int get declaredSize => _header.uncompressedSize;

  /// The entry's bytes. A declared size over [cap] is `PackageTooLarge`, data
  /// that does not match the header is `PackageTooLarge` or `NotAZip`; every
  /// problem names [path].
  Uint8List inflate(int cap) {
    if (declaredSize > cap) throw PackageProblemError(PackageTooLarge(path));
    return inflateZipEntry(_header, path);
  }
}

/// The whitelisted entries of a plugin zip, still raw bytes.
class ZipContents {
  const ZipContents({
    required this.manifest,
    required this.scripts,
    this.icon,
    this.iconProblem,
  });

  /// `plugin.json` bytes.
  final Uint8List manifest;

  /// `src/` files by name (`search.js`), bytes not yet decoded.
  final Map<String, Uint8List> scripts;

  /// `icon.png` bytes, null when absent or [iconProblem] says it is bad.
  final Uint8List? icon;

  /// Why the icon was dropped (for logs); null when kept or absent.
  final String? iconProblem;
}

/// The whitelisted entries of a skin zip, still raw bytes / lazy headers.
class SkinZipContents {
  const SkinZipContents({
    required this.manifest,
    this.assetHeaders = const {},
    this.previewHeaders = const {},
  });

  /// `skin.json` bytes (at most [maxSeekbarJsonBytes]).
  final Uint8List manifest;

  /// `assets/` entries by bare file name (`t.png`), headers only.
  final Map<String, ZipAssetEntry> assetHeaders;

  /// Preview image entries by relative path (`preview/seekbar-light.webp` or
  /// `seekbar-light.webp`), headers only.
  final Map<String, ZipAssetEntry> previewHeaders;
}

/// The one file read from a skill zip, and how many others were left out.
typedef SkillZipContents = ({Uint8List skillMd, int ignored});

/// File names that say a zip is a plugin or a program, not a skill.
final _codeName = RegExp(
  r'(^plugin\.json|\.(js|mjs|cjs|ts|py|sh|bash|zsh|fish|ps1|bat|cmd|rb|pl|php|lua'
  r'|wasm|exe|dll|so|dylib|jar))$',
);

({List<ZipFileHeader> headers, String prefix}) _scanAndValidateZip(
  Uint8List bytes, {
  required int maxBytes,
  required int maxUnpacked,
  required String manifestName,
}) {
  if (bytes.length > maxBytes) {
    throw const PackageProblemError(PackageTooLarge());
  }
  final headers = readZipHeaders(bytes);
  for (final header in headers) {
    checkEntryName(header.filename);
    checkNotSymlink(header);
  }
  checkNoDuplicateNames(headers.map((h) => h.filename));
  var declaredTotal = 0;
  for (final header in headers) {
    declaredTotal += header.uncompressedSize;
    if (declaredTotal > maxUnpacked) {
      throw PackageProblemError(PackageTooLarge(header.filename));
    }
  }
  final folder = topFolder(
    headers.map((h) => h.filename).toList(),
    manifestName: manifestName,
  );
  return (headers: headers, prefix: folder == null ? '' : '$folder/');
}

/// Reads [bytes] as a plugin zip entirely in memory. Throws
/// [PackageProblemError] for any rule broken; nothing is partly returned.
///
/// Only `plugin.json`, `icon.png` and `src/<name>.js` are inflated.
/// Other entries are ignored (a nested `plugin.zip` included) but their names, count
/// and declared sizes still count toward the limits. Every inflate is capped
/// at the entry's declared size, which is first checked against the entry's
/// cap, so an entry whose header lies about its size is refused instead of
/// filling memory.
///
/// Synchronous and CPU-bound on up to 5 MiB: callers run it in `Isolate.run`.
ZipContents readZip(Uint8List bytes) {
  final (:headers, :prefix) = _scanAndValidateZip(
    bytes,
    maxBytes: maxPackageBytes,
    maxUnpacked: maxUnpackedBytes,
    manifestName: 'plugin.json',
  );
  Uint8List? manifest;
  Uint8List? icon;
  String? droppedIcon;
  final scripts = <String, Uint8List>{};
  var inflatedTotal = 0;
  for (final header in headers) {
    if (isFinderMetadata(header.filename)) continue;
    final name = header.filename.substring(prefix.length);
    final scriptMatch = _scriptPath.firstMatch(name);
    final int cap;
    if (name == 'plugin.json') {
      cap = maxManifestBytes;
    } else if (name == 'icon.png') {
      cap = maxIconBytes;
    } else if (scriptMatch != null) {
      cap = maxScriptBytes;
    } else {
      continue;
    }
    final isIcon = name == 'icon.png';
    final Uint8List data;
    try {
      if (header.uncompressedSize > cap) {
        throw PackageProblemError(PackageTooLarge(header.filename));
      }
      data = inflateZipEntry(header);
    } on PackageProblemError catch (e) {
      // A broken icon is dropped like any bad icon; anything else is fatal.
      if (!isIcon) rethrow;
      droppedIcon = e.problem is PackageTooLarge
          ? 'over $cap B'
          : 'cannot be read';
      continue;
    }
    inflatedTotal += data.length;
    if (inflatedTotal > maxUnpackedBytes) {
      throw PackageProblemError(PackageTooLarge(header.filename));
    }
    if (name == 'plugin.json') {
      manifest = data;
    } else if (isIcon) {
      droppedIcon = iconProblem(data);
      icon = droppedIcon == null ? data : null;
    } else {
      scripts[scriptMatch!.group(1)!] = data;
    }
  }
  if (manifest == null) throw const PackageProblemError(MissingManifest());
  return ZipContents(
    manifest: manifest,
    scripts: scripts,
    icon: icon,
    iconProblem: droppedIcon,
  );
}

/// Reads [bytes] as a skin zip entirely in memory using the seekbar size caps
/// (1 MiB zip / unpacked, 256 KiB `skin.json`, at most 50 entries) and the
/// same zip safety checks as [readZip].
///
/// Only `skin.json` is inflated here; `assets/` and preview images are kept
/// as lazy [ZipAssetEntry] headers so unreferenced files are never inflated
/// and broken preview images can be dropped without blocking the skin. Any
/// `.js` entry is refused with [CodeNotAllowed].
SkinZipContents readSkinZip(Uint8List bytes) {
  final (:headers, :prefix) = _scanAndValidateZip(
    bytes,
    maxBytes: maxSeekbarPackageBytes,
    maxUnpacked: maxSeekbarUnpackedBytes,
    manifestName: 'skin.json',
  );
  Uint8List? manifest;
  final assetHeaders = <String, ZipAssetEntry>{};
  final previewHeaders = <String, ZipAssetEntry>{};
  final codeEntries = <String>[];
  for (final header in headers) {
    if (isFinderMetadata(header.filename)) continue;
    final name = header.filename.substring(prefix.length);
    if (name.toLowerCase().endsWith('.js')) {
      codeEntries.add(name);
      continue;
    }
    if (name == 'skin.json') {
      if (header.uncompressedSize > maxSeekbarJsonBytes) {
        throw PackageProblemError(PackageTooLarge(name));
      }
      manifest = inflateZipEntry(header, name);
    } else if (name.startsWith('assets/') &&
        assetFileName.hasMatch(name.substring(7))) {
      assetHeaders[name.substring(7)] = ZipAssetEntry._(name, header);
    } else if (skinPreviewPathPattern.hasMatch(name) && !name.contains('..')) {
      previewHeaders[name] = ZipAssetEntry._(name, header);
    }
  }
  if (manifest == null) throw const PackageProblemError(MissingManifest());
  if (codeEntries.isNotEmpty) {
    codeEntries.sort();
    throw PackageProblemError(CodeNotAllowed(codeEntries.first));
  }
  return SkinZipContents(
    manifest: manifest,
    assetHeaders: Map.unmodifiable(assetHeaders),
    previewHeaders: Map.unmodifiable(previewHeaders),
  );
}

/// Reads [bytes] as a skill zip with the safety checks of [readZip]. Only the
/// `SKILL.md`, at the root or in one folder around everything, is inflated.
///
/// A zip that carries code is [CodeNotAllowed], also when it has no
/// `SKILL.md`: a plugin zip must be told so. That is a message, not the guard;
/// the guard is that nothing but `SKILL.md` is ever inflated.
SkillZipContents readSkillZip(Uint8List bytes) {
  final (:headers, :prefix) = _scanAndValidateZip(
    bytes,
    maxBytes: maxSkillZipBytes,
    maxUnpacked: maxSkillZipBytes,
    manifestName: 'SKILL.md',
  );
  ZipFileHeader? skill;
  var ignored = 0;
  final code = <String>[];
  for (final header in headers) {
    final path = header.filename;
    if (path.endsWith('/') || isFinderMetadata(path)) continue;
    if (_codeName.hasMatch(path.split('/').last.toLowerCase())) {
      code.add(path);
    } else if (path == '${prefix}SKILL.md') {
      skill = header;
    } else {
      ignored++;
    }
  }
  if (code.isNotEmpty) {
    code.sort();
    throw PackageProblemError(CodeNotAllowed(code.first));
  }
  if (skill == null) throw const PackageProblemError(MissingManifest());
  if (skill.uncompressedSize > maxSkillFileBytes) {
    throw PackageProblemError(PackageTooLarge(skill.filename));
  }
  return (skillMd: inflateZipEntry(skill), ignored: ignored);
}

/// [readSkillZip] off the UI thread.
Future<SkillZipContents> readSkillZipInIsolate(Uint8List bytes) =>
    Isolate.run(() => readSkillZip(bytes));

/// The central directory of [bytes], checked by [scanZipDirectory] first.
/// Names are not checked here. Throws [PackageProblemError].
List<ZipFileHeader> readZipHeaders(
  Uint8List bytes, {
  int maxEntries = maxZipEntries,
}) {
  // Cheap walk first: the parser below allocates per central record.
  final expected = scanZipDirectory(bytes, maxEntries: maxEntries);
  final directory = ZipDirectory();
  try {
    directory.read(InputMemoryStream(bytes));
  } on Object {
    // The zip parser throws several types on hostile input; all mean the
    // same here.
    throw const PackageProblemError(NotAZip('central directory'));
  }
  if (directory.fileHeaders.length != expected) {
    throw const PackageProblemError(NotAZip('entry count'));
  }
  return directory.fileHeaders;
}

/// Inflates one entry: stored or deflate, not encrypted. The output is
/// capped at the declared size by a stream of our own, so data longer than
/// declared is `PackageTooLarge` whatever the zip package does; any other
/// failure is `NotAZip`. The size and CRC32 must match the header.
Uint8List inflateZipEntry(ZipFileHeader header, [String? label]) {
  final name = label ?? header.filename;
  final method = header.compressionMethod;
  if (header.generalPurposeBitFlag & 1 != 0) {
    throw PackageProblemError(NotAZip('encrypted: $name'));
  }
  if (method != 0 && method != 8) {
    throw PackageProblemError(NotAZip('compression $method: $name'));
  }
  final declared = header.uncompressedSize;
  final Uint8List raw;
  try {
    // The zip parser reads the local header lazily and may throw any type
    // on hostile input.
    final file = header.file;
    if (file == null) throw PackageProblemError(NotAZip('no data: $name'));
    raw = file.getRawContent();
  } on PackageProblemError {
    rethrow;
  } on Object {
    throw PackageProblemError(NotAZip('local header: $name'));
  }
  final Uint8List data;
  if (method == 0) {
    if (raw.length > declared) throw PackageProblemError(PackageTooLarge(name));
    data = raw;
  } else {
    final out = CappedOutput(declared);
    try {
      data = inflateRawCapped(raw, out);
    } on OutputOverrun {
      throw PackageProblemError(PackageTooLarge(name));
    } on FormatException {
      throw PackageProblemError(NotAZip('cannot inflate: $name'));
    }
  }
  if (data.length != declared ||
      undoBreak != 4 && getCrc32(data) != header.crc32) {
    throw PackageProblemError(NotAZip('size or checksum: $name'));
  }
  return data;
}
