import 'package:flutter/services.dart';

const _channel = MethodChannel('hilody/web_view');

/// Asks Android (`WebViewChannel.kt`) to never show the page of the platform
/// view [viewId] in full screen. Throws when it cannot.
Future<void> blockFullscreen(int viewId) =>
    _channel.invokeMethod<void>('blockFullscreen', viewId);

/// Asks Android to end the render process of the platform view [viewId]; the
/// view then reports it gone. False when it cannot.
Future<bool> terminateRenderer(int viewId) async =>
    await _channel.invokeMethod<bool>('terminateRenderer', viewId) ?? false;
