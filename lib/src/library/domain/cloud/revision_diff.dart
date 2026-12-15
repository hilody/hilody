enum RevisionDiff { unchanged, restore, snapshot }

RevisionDiff revisionDiff(String? previous, String? status, String next) {
  if (previous != next) return RevisionDiff.snapshot;
  return status == 'present' ? RevisionDiff.unchanged : RevisionDiff.restore;
}
