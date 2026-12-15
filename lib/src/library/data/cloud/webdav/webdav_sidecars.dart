import '../../../../storage/domain/cloud/remote_entry.dart';

String davDirectory(String path) {
  final i = path.lastIndexOf('/');
  return i < 0 ? '' : path.substring(0, i);
}

/// Populate during listing. Resolve after the last batch so the XML order
/// does not affect matches, including a sidecar listed after its track.
final class WebDavSidecars {
  final _files = <String, Map<String, RemoteEntry>>{};
  void add(RemoteEntry entry) {
    final folder = davDirectory(entry.locator);
    (_files[folder] ??= {})[entry.name.toLowerCase()] = entry;
  }

  String _stem(String locator) {
    final base = locator.split('/').last;
    final dot = base.lastIndexOf('.');
    return (dot < 0 ? base : base.substring(0, dot)).toLowerCase();
  }

  String? lyrics(String locator) =>
      _files[davDirectory(locator)]?['${_stem(locator)}.lrc']?.locator;
  RemoteEntry? cover(String locator, int limit) {
    final files = _files[davDirectory(locator)];
    if (files == null) return null;
    for (final stem in [_stem(locator), 'cover', 'folder', 'front']) {
      for (final ext in ['jpg', 'jpeg', 'png']) {
        final entry = files['$stem.$ext'];
        if (entry != null && (entry.size ?? 0) <= limit) return entry;
      }
    }
    return null;
  }
}
