import 'cover_colors.dart';
import 'remote_covers.dart';

/// Colours of a cached plugin cover. Never throws; null means no colours
/// (a near-gray image, an unknown cover key, or a failure). May compute the
/// colours and store them, so the answer is cheap the next time.
abstract interface class RemoteCoverColors {
  Future<CoverColors?> colorsOf(RemoteCoverFiles files);
}

/// The default: no colours. The app overrides the provider with the online
/// module's implementation.
class NoRemoteCoverColors implements RemoteCoverColors {
  const NoRemoteCoverColors();

  @override
  Future<CoverColors?> colorsOf(RemoteCoverFiles files) async => null;
}
