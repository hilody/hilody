import 'package:flutter/services.dart';

import '../domain/link_opener.dart';

/// Android and iOS: the `hilody/links` channel. The native side
/// (`LinkChannel.kt`: `ACTION_VIEW` and `ACTION_SEND`;
/// `LinkChannel.swift`: `UIApplication.open` and `UIActivityViewController`)
/// checks the link again; any failure answers false. The link is never logged
/// (platform exception texts can hold it).
class ChannelLinkOpener implements LinkOpener {
  ChannelLinkOpener({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel('hilody/links');

  final MethodChannel _channel;

  @override
  Future<bool> open(Uri link) => _send('open', link);

  @override
  Future<bool> share(Uri link) => _send('share', link);

  Future<bool> _send(String method, Uri link) async {
    if (!isOpenableLink(link)) return false;
    try {
      final done = await _channel.invokeMethod<bool>(method, {
        'url': link.toString(),
      });
      return done ?? false;
    } catch (_) {
      // PlatformException, MissingPluginException or a bad reply type.
      return false;
    }
  }
}
