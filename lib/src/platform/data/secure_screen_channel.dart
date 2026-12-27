import 'dart:async' show unawaited;

import 'package:flutter/services.dart';
import 'package:logging/logging.dart';

import '../domain/secure_screen.dart';

/// Android: the `hilody/secure_screen` channel (`SecureScreenChannel.kt`, the
/// window's `FLAG_SECURE`).
class ChannelSecureScreen implements SecureScreen {
  ChannelSecureScreen({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel('hilody/secure_screen');

  final MethodChannel _channel;
  final _holds = <Object>{};

  @override
  void Function() hold() {
    final holder = Object();
    _holds.add(holder);
    // Sent on every hold, so a call that failed earlier is made good.
    unawaited(_set(true));
    return () {
      if (_holds.remove(holder) && _holds.isEmpty) unawaited(_set(false));
    };
  }

  Future<void> _set(bool secure) async {
    try {
      await _channel.invokeMethod<void>('set', {'secure': secure});
    } on Exception catch (e) {
      Logger('platform').warning('Secure screen failed (${e.runtimeType})');
    }
  }
}
