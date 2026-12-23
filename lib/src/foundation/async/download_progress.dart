enum DownloadStage { waiting, downloading, installing }

/// What one running package download is doing. "Not here", "here" and "failed"
/// stay with the owner.
class DownloadProgress {
  const DownloadProgress.waiting() : this._(DownloadStage.waiting, 0, null);
  const DownloadProgress.downloading(int received, int? total)
    : this._(DownloadStage.downloading, received, total);
  const DownloadProgress.installing()
    : this._(DownloadStage.installing, 0, null);
  const DownloadProgress._(this.stage, this.received, this.total);

  final DownloadStage stage;
  final int received;
  final int? total;

  /// Share received, 0 to 1; null while the total is unknown.
  double? get fraction {
    final t = total;
    if (t == null || t <= 0) return null;
    return (received / t).clamp(0.0, 1.0);
  }

  bool get canCancel => stage != DownloadStage.installing;

  @override
  bool operator ==(Object other) =>
      other is DownloadProgress &&
      other.stage == stage &&
      other.received == received &&
      other.total == total;

  @override
  int get hashCode => Object.hash(stage, received, total);
}
