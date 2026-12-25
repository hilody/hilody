import 'package:flutter/services.dart';

const _channel = MethodChannel('hilody/web_data');

/// Asks the platform (`WebDataChannel.kt`, `WebDataChannel.swift`) to remove
/// all data of all web pages. False when it cannot do that on this device;
/// throws when removing failed.
Future<bool> clearWebsiteData() async =>
    await _channel.invokeMethod<bool>('clear') ?? false;
