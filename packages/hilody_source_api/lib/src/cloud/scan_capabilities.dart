enum ListingMode { propfindInfinity, propfindDepth1 }

enum ChangeSignal { treeEtag, none }

enum MoveKey { fileId, sizeEtag, none }

/// Measured by the adapter on each full scan.
final class ScanCapabilities {
  const ScanCapabilities({
    required this.listingMode,
    required this.changeSignal,
    required this.moveKey,
    required this.childCounts,
    required this.gzip,
    required this.rangeReads,
  });
  final ListingMode listingMode;
  final ChangeSignal changeSignal;
  final MoveKey moveKey;
  final bool childCounts;
  final bool gzip;
  final bool rangeReads;

  Map<String, Object> toJson() => {
    'listingMode': listingMode.name,
    'changeSignal': changeSignal.name,
    'moveKey': moveKey.name,
    'childCounts': childCounts,
    'gzip': gzip,
    'rangeReads': rangeReads,
  };

  factory ScanCapabilities.fromJson(Map<String, dynamic> json) =>
      ScanCapabilities(
        listingMode: ListingMode.values.byName(json['listingMode'] as String),
        changeSignal: ChangeSignal.values.byName(
          json['changeSignal'] as String,
        ),
        moveKey: MoveKey.values.byName(json['moveKey'] as String),
        childCounts: json['childCounts'] as bool,
        gzip: json['gzip'] as bool,
        rangeReads: json['rangeReads'] as bool,
      );
}
