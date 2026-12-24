import 'scan_capabilities.dart';

/// A root check can skip listing only with a reliable change signal.
final class ScanProbe {
  const ScanProbe({required this.caps, this.rootEtag});
  final ScanCapabilities caps;
  final String? rootEtag;

  bool unchangedSince(String? previousEtag) =>
      caps.changeSignal == ChangeSignal.treeEtag &&
      rootEtag != null &&
      rootEtag!.isNotEmpty &&
      rootEtag == previousEtag;
}
