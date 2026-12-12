import '../../plugins/domain/package/seekbar_spec.dart' as pspec;
import 'seek_bar_style.dart';

/// Why an installed seek bar plugin cannot be drawn.
enum UnreadableReason {
  /// The stored manifest no longer reads (or has no `seekbar` block).
  broken,

  /// The package folder is gone and can be downloaded again.
  packageMissing,

  /// The package folder is gone and only the user can pick the file again.
  reinstallFromFile,
}

/// The `seekbar` base of a plugin spec as a built-in style.
SeekBarStyle seekBaseOf(pspec.SeekbarSpec seekbar) => switch (seekbar.track) {
  pspec.WaveTrack(:final kind) => switch (kind) {
    pspec.WaveKind.bars => SeekBarStyle.bars,
    pspec.WaveKind.dots => SeekBarStyle.dots,
    pspec.WaveKind.line => SeekBarStyle.line,
    pspec.WaveKind.mirror => SeekBarStyle.mirror,
  },
  pspec.SquigTrack() => SeekBarStyle.squiggle,
  pspec.StrandsTrack() => SeekBarStyle.strands,
  pspec.FlatTrack() => SeekBarStyle.flat,
};

/// One installed seek bar plugin as the style list and the resolver see it.
/// Equality covers everything the app shows or draws from it, so providers
/// built on it rebuild only on a real change ([revision] is the row's
/// `updated_at`; a package switch changes it and [packageDir]).
class InstalledSeekStyle {
  const InstalledSeekStyle({
    required this.installId,
    required this.packageDir,
    required this.name,
    required this.revision,
    this.author,
    this.description = '',
    this.spec,
    this.unreadable,
  });

  final String installId;

  /// Folder of the package, null for a row without one.
  final String? packageDir;
  final String name;
  final String? author;
  final String description;
  final int revision;

  /// The parsed `seekbar` block; null when the manifest does not read.
  final pspec.SeekbarSpec? spec;

  /// Set when the plugin cannot be drawn: it stays the stored choice, the
  /// app draws Vạch and says why.
  final UnreadableReason? unreadable;

  bool get isReadable => unreadable == null && spec != null;

  /// Whether the plugin may stand in as the ★ style (no waveform needed).
  bool get canBeFallback => switch (spec?.track) {
    pspec.FlatTrack() || pspec.SquigTrack() || pspec.StrandsTrack() => true,
    _ => false,
  };

  /// The built-in style this plugin is drawn on; bars when unreadable.
  SeekBarStyle get base {
    final s = spec;
    return s == null ? SeekBarStyle.bars : seekBaseOf(s);
  }

  @override
  bool operator ==(Object other) =>
      other is InstalledSeekStyle &&
      other.installId == installId &&
      other.packageDir == packageDir &&
      other.name == name &&
      other.author == author &&
      other.description == description &&
      other.revision == revision &&
      other.unreadable == unreadable &&
      (other.spec == null) == (spec == null);

  @override
  int get hashCode => Object.hash(
    installId,
    packageDir,
    name,
    author,
    description,
    revision,
    unreadable,
    spec == null,
  );
}

/// Every installed seek bar plugin, sorted by name (case-insensitive) then
/// install id. Compared by value, so a provider holding it notifies only on a
/// real change.
class InstalledSeekStyles {
  InstalledSeekStyles(Iterable<InstalledSeekStyle> styles)
    : list = List.unmodifiable(
        styles.toList()..sort((a, b) {
          final byName = a.name.toLowerCase().compareTo(b.name.toLowerCase());
          return byName != 0 ? byName : a.installId.compareTo(b.installId);
        }),
      ),
      byId = Map.unmodifiable({for (final s in styles) s.installId: s});

  static final empty = InstalledSeekStyles(const []);

  final List<InstalledSeekStyle> list;
  final Map<String, InstalledSeekStyle> byId;

  @override
  bool operator ==(Object other) {
    if (other is! InstalledSeekStyles || other.list.length != list.length) {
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
