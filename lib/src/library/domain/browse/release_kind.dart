/// Which shelf an album belongs to on an artist page.
enum ReleaseKind { album, singleEp, appearsOn }

/// Classifies an album on an artist page:
/// - Various Artists ([isVa]) or not owned by the artist ([isOwner] false)
///   goes to "Appears on" ([ReleaseKind.appearsOn]);
/// - `single` or `ep` release type tag goes to "Singles & EPs"
///   ([ReleaseKind.singleEp]);
/// - everything else (including an artist's own `compilation`) stays in
///   "Albums" ([ReleaseKind.album]).
ReleaseKind kindOf(
  String? releaseType, {
  required bool isVa,
  required bool isOwner,
}) {
  if (isVa || !isOwner) return ReleaseKind.appearsOn;
  final normalized = releaseType?.trim().toLowerCase();
  if (normalized == 'single' || normalized == 'ep') {
    return ReleaseKind.singleEp;
  }
  return ReleaseKind.album;
}
