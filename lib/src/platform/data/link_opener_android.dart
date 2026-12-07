import 'package:flutter/services.dart';

import '../domain/link_opener.dart';

/// Android: `ACTION_VIEW` through the `kanaru/links` channel. The native
/// side checks the link again; any failure answers false. The link is never
/// logged (platform exception texts can hold it).
class AndroidLinkOpener implements LinkOpener {
  AndroidLinkOpener({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel('kanaru/links');

  final MethodChannel _channel;

  @override
  Future<bool> open(Uri link) async {
    if (!isOpenableLink(link)) return false;
    try {
      final opened = await _channel.invokeMethod<bool>('open', {
        'url': link.toString(),
      });
      return opened ?? false;
    } catch (_) {
      // PlatformException, MissingPluginException or a bad reply type.
      return false;
    }
  }
}
