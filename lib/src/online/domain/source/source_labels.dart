import '../../../library/domain/history/history_days.dart';
import '../contract/online_capabilities.dart';

enum LastUseKind { inUse, today, yesterday, daysAgo, never }

/// When a source was last used, as the sheet words it.
class LastUseLabel {
  const LastUseLabel(this.kind, [this.days = 0]);

  final LastUseKind kind;

  /// Whole days ago; meaningful for [LastUseKind.daysAgo] only.
  final int days;

  @override
  bool operator ==(Object other) =>
      other is LastUseLabel && other.kind == kind && other.days == days;

  @override
  int get hashCode => Object.hash(kind, days);

  @override
  String toString() => 'LastUseLabel($kind, $days)';
}

/// The current source is in use; others count calendar days (a 23 or 25 hour
/// day is still one) from the last use. A stamp in the future reads as today.
LastUseLabel lastUseLabel({
  required bool isCurrent,
  required DateTime? usedAt,
  required DateTime now,
}) {
  if (isCurrent) return const LastUseLabel(LastUseKind.inUse);
  if (usedAt == null) return const LastUseLabel(LastUseKind.never);
  final days = daysBetween(usedAt, now);
  if (days <= 0) return const LastUseLabel(LastUseKind.today);
  if (days == 1) return const LastUseLabel(LastUseKind.yesterday);
  return LastUseLabel(LastUseKind.daysAgo, days);
}

enum CapabilityKind { parts, searchAndLink, searchOnly }

/// What a never-used source offers, from its manifest scripts.
class CapabilityLine {
  const CapabilityLine(
    this.kind, {
    this.home = false,
    this.genre = false,
    this.link = false,
  });

  final CapabilityKind kind;
  final bool home;
  final bool genre;
  final bool link;

  @override
  bool operator ==(Object other) =>
      other is CapabilityLine &&
      other.kind == kind &&
      other.home == home &&
      other.genre == genre &&
      other.link == link;

  @override
  int get hashCode => Object.hash(kind, home, genre, link);

  @override
  String toString() => 'CapabilityLine($kind, $home, $genre, $link)';
}

/// Null when the manifest is unknown.
CapabilityLine? capabilityLine(OnlineCapabilities? c) {
  if (c == null) return null;
  if (c.home || c.genre) {
    return CapabilityLine(
      CapabilityKind.parts,
      home: c.home,
      genre: c.genre,
      link: c.resolve,
    );
  }
  return CapabilityLine(
    c.resolve ? CapabilityKind.searchAndLink : CapabilityKind.searchOnly,
  );
}
