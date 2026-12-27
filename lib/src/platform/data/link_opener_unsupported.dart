import '../domain/link_opener.dart';

/// Platforms without a link handler: nothing opens.
class UnsupportedLinkOpener implements LinkOpener, ExternalLinkOpener {
  const UnsupportedLinkOpener();

  @override
  Future<bool> open(Uri link) async => false;

  @override
  Future<bool> share(Uri link) async => false;

  @override
  Future<bool> openExternal(Uri link) async => false;
}
