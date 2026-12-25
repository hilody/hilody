import 'dart:typed_data';

import '../../plugins/domain/package/seekbar_spec.dart' as pspec;
import 'seek_bar_style.dart';

/// Why an installed seek bar skin cannot be drawn.
enum UnreadableReason {
  /// The stored manifest no longer reads, has no `seekbar` block, or an asset
  /// failed to decode at runtime.
  broken,

  /// The package folder is gone and can be downloaded again.
  packageMissing,

  /// The package folder is gone and only the user can pick the file again.
  reinstallFromFile,
}

/// The `seekbar` base of a skin spec as a built-in style.
SeekBarStyle seekBaseOf(pspec.SeekbarSpec seekbar) => switch (seekbar.track) {
  pspec.WaveTrack(:final kind) => switch (kind) {
    pspec.WaveKind.bars => SeekBarStyle.bars,
    pspec.WaveKind.dots => SeekBarStyle.dots,
    pspec.WaveKind.line => SeekBarStyle.line,
    pspec.WaveKind.mirror => SeekBarStyle.mirror,
  },
  pspec.SquigTrack() => SeekBarStyle.squiggle,
  pspec.StrandsTrack() => SeekBarStyle.strands,
  pspec.FlatTrack() || pspec.SceneTrack() => SeekBarStyle.flat,
};

/// Reads one referenced asset by bare file name (`t.png`, `vinyl.json`) from an
/// installed skin's package folder; null when missing or unreadable.
typedef SkinAssetReader = Future<Uint8List?> Function(String name);

/// Version identity of an installed skin package for runtime decode-failure
/// tracking. Any change to [version], [sha256], or [revision] represents an
/// update or reinstall and invalidates a prior failure entry.
class SkinDecodeStamp {
  const SkinDecodeStamp({
    required this.version,
    required this.sha256,
    required this.revision,
  });

  final int version;
  final String sha256;
  final int revision;

  @override
  bool operator ==(Object other) =>
      other is SkinDecodeStamp &&
      other.version == version &&
      other.sha256 == sha256 &&
      other.revision == revision;

  @override
  int get hashCode => Object.hash(version, sha256, revision);
}

/// One installed seek bar skin as the style list, resolver and decoder see it.
///
/// Equality covers everything the app shows or draws from it (including
/// [version], [sha256] and [revision], so an update or reinstall is a new
/// value and a new decode key), and deliberately ignores [readAsset] closure
/// identity so unrelated list rebuilds do not trigger re-decodes.
class InstalledSkinSeekStyle {
  const InstalledSkinSeekStyle({
    required this.installId,
    required this.name,
    required this.version,
    required this.sha256,
    required this.revision,
    this.author,
    this.description = '',
    this.spec,
    this.readAsset,
    this.readPreview,
    this.readManifest,
    this.unreadable,
    this.previewLight,
    this.previewDark,
    this.hasUpdate = false,
  });

  final String installId;
  final String name;
  final int version;

  /// Lower-case hex SHA-256 of the installed package zip.
  final String sha256;

  /// Monotonic row revision (e.g. `updated_at`); distinguishes same-version
  /// repairs or reinstalls.
  final int revision;

  final String? author;
  final String description;

  /// The parsed `seekbar` block; null when the manifest does not read.
  final pspec.SeekbarSpec? spec;

  /// Reads referenced assets (`t.png`, `vinyl.json`) from this skin's package
  /// `assets/` folder; null when no package folder is available.
  final SkinAssetReader? readAsset;

  /// Reads preview images (`seekbar-light.webp`, `preview/seekbar-dark.png`)
  /// from this skin's package folder; falls back to [readAsset] when omitted.
  final SkinAssetReader? readPreview;

  /// Reads this skin's whole `skin.json` as installed; null when no package
  /// folder is available.
  final Future<Uint8List?> Function()? readManifest;

  /// Set when the skin cannot be drawn: it stays the stored choice, the app
  /// falls back to Vạch (main) or Thanh phẳng (★) and reports why.
  final UnreadableReason? unreadable;

  /// Relative asset path of `preview.seekbar.light` inside the package, or null.
  final String? previewLight;

  /// Relative asset path of `preview.seekbar.dark` inside the package, or null.
  final String? previewDark;

  /// Whether a newer version is available in the skin's repository (wired in
  /// phase 6; defaults to false).
  final bool hasUpdate;

  /// Preview image asset path for the requested theme brightness, or null.
  String? previewAssetFor({required bool dark}) =>
      dark ? previewDark : previewLight;

  SkinDecodeStamp get decodeStamp =>
      SkinDecodeStamp(version: version, sha256: sha256, revision: revision);

  bool get isReadable => unreadable == null && spec != null;

  /// Pictures on the flat bar: nothing to tune, and named apart from it.
  bool get isScene => spec?.track is pspec.SceneTrack;

  /// Whether the skin may stand in as the ★ style (no waveform needed).
  bool get canBeFallback => switch (spec?.track) {
    pspec.FlatTrack() ||
    pspec.SceneTrack() ||
    pspec.SquigTrack() ||
    pspec.StrandsTrack() => true,
    _ => false,
  };

  /// The built-in style this skin is drawn on; bars when unreadable.
  SeekBarStyle get base {
    final s = spec;
    return s == null ? SeekBarStyle.bars : seekBaseOf(s);
  }

  /// A copy of this style flagged with [reason].
  InstalledSkinSeekStyle withUnreadable(UnreadableReason reason) =>
      unreadable == reason
      ? this
      : InstalledSkinSeekStyle(
          installId: installId,
          name: name,
          version: version,
          sha256: sha256,
          revision: revision,
          author: author,
          description: description,
          spec: spec,
          readAsset: readAsset,
          readPreview: readPreview,
          readManifest: readManifest,
          unreadable: reason,
          previewLight: previewLight,
          previewDark: previewDark,
          hasUpdate: hasUpdate,
        );

  /// The reason this skin cannot be drawn, combining its package-level
  /// [unreadable] reason with any matching runtime decode failure in
  /// [failures] (reported as [UnreadableReason.broken]).
  UnreadableReason? effectiveUnreadable(SkinDecodeFailures failures) {
    if (unreadable != null) return unreadable;
    if (spec == null || failures.isFailed(this)) return UnreadableReason.broken;
    return null;
  }

  /// This style with [UnreadableReason.broken] applied when it has no
  /// package-level reason yet and matches a runtime decode failure in
  /// [failures].
  InstalledSkinSeekStyle applyingFailures(SkinDecodeFailures? failures) {
    if (failures == null || unreadable != null || !failures.isFailed(this)) {
      return this;
    }
    return withUnreadable(UnreadableReason.broken);
  }

  @override
  bool operator ==(Object other) =>
      other is InstalledSkinSeekStyle &&
      other.installId == installId &&
      other.name == name &&
      other.version == version &&
      other.sha256 == sha256 &&
      other.revision == revision &&
      other.author == author &&
      other.description == description &&
      other.unreadable == unreadable &&
      other.previewLight == previewLight &&
      other.previewDark == previewDark &&
      other.hasUpdate == hasUpdate &&
      (other.spec == null) == (spec == null);

  @override
  int get hashCode => Object.hash(
    installId,
    name,
    version,
    sha256,
    revision,
    author,
    description,
    unreadable,
    previewLight,
    previewDark,
    hasUpdate,
    spec == null,
  );
}

/// Every installed seek bar skin, sorted by name (case-insensitive) then
/// install id. Compared by value, so a provider holding it notifies only on a
/// real change.
class InstalledSkinSeekStyles {
  InstalledSkinSeekStyles(Iterable<InstalledSkinSeekStyle> styles)
    : list = List.unmodifiable(
        styles.toList()..sort((a, b) {
          final byName = a.name.toLowerCase().compareTo(b.name.toLowerCase());
          return byName != 0 ? byName : a.installId.compareTo(b.installId);
        }),
      ),
      byId = Map.unmodifiable({for (final s in styles) s.installId: s});

  static final empty = InstalledSkinSeekStyles(const []);

  final List<InstalledSkinSeekStyle> list;
  final Map<String, InstalledSkinSeekStyle> byId;

  @override
  bool operator ==(Object other) {
    if (other is! InstalledSkinSeekStyles || other.list.length != list.length) {
      return false;
    }
    for (var i = 0; i < list.length; i++) {
      if (other.list[i] != list[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hashAll(list);
}

/// In-memory set of installed skins whose assets failed to decode at runtime.
///
/// Keyed by `installId -> SkinDecodeStamp`, so an update or reinstall (new
/// version, sha256, or revision) immediately ceases to match and clears on
/// reconciliation. Compared by value so watchers rebuild only on real changes.
class SkinDecodeFailures {
  SkinDecodeFailures._(Map<String, SkinDecodeStamp> byId)
    : byId = Map.unmodifiable(byId);

  static final empty = SkinDecodeFailures._(const {});

  final Map<String, SkinDecodeStamp> byId;

  bool get isEmpty => byId.isEmpty;

  /// True when [skin] failed to decode at its current [InstalledSkinSeekStyle.decodeStamp].
  bool isFailed(InstalledSkinSeekStyle skin) =>
      byId[skin.installId] == skin.decodeStamp;

  /// Returns a set including [skin]'s current stamp, or `this` if unchanged.
  SkinDecodeFailures withFailure(InstalledSkinSeekStyle skin) {
    if (byId[skin.installId] == skin.decodeStamp) return this;
    return SkinDecodeFailures._({...byId, skin.installId: skin.decodeStamp});
  }

  /// Drops the failure entry for [installId], or returns `this` if absent.
  SkinDecodeFailures without(String installId) {
    if (!byId.containsKey(installId)) return this;
    final next = Map<String, SkinDecodeStamp>.from(byId)..remove(installId);
    return SkinDecodeFailures._(next);
  }

  /// Drops entries whose skin was removed or updated/reinstalled (new version,
  /// sha256 or revision); returns `this` when nothing changed.
  SkinDecodeFailures reconciled(Map<String, InstalledSkinSeekStyle> installed) {
    if (byId.isEmpty) return this;
    var changed = false;
    final kept = <String, SkinDecodeStamp>{};
    for (final entry in byId.entries) {
      final current = installed[entry.key];
      if (current != null && current.decodeStamp == entry.value) {
        kept[entry.key] = entry.value;
      } else {
        changed = true;
      }
    }
    return changed ? SkinDecodeFailures._(kept) : this;
  }

  @override
  bool operator ==(Object other) {
    if (other is! SkinDecodeFailures || other.byId.length != byId.length) {
      return false;
    }
    for (final entry in byId.entries) {
      if (other.byId[entry.key] != entry.value) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hashAllUnordered(
    byId.entries.map((e) => Object.hash(e.key, e.value)),
  );
}
