import 'package:flutter/services.dart';

const _channel = MethodChannel('hilody/web_data');

/// Asks the platform (`WebDataChannel.kt`, `WebDataChannel.swift`) to remove
/// all data of all web pages. False when it cannot do that on this device;
/// throws when removing failed.
Future<bool> clearWebsiteData() async =>
    await _channel.invokeMethod<bool>('clear') ?? false;

/// Android only: removes everything the WebView keeps for the registrable
/// domain of [url] (cookies, storage, caches). False when it cannot.
Future<bool> clearWebSite(Uri url) async =>
    await _channel.invokeMethod<bool>('clearSite', {'url': '$url'}) ?? false;

/// Android only: the cookies the system would hand to [url], one raw line each
/// (`name=value; domain=…; partitioned`), or `name=value` alone when the
/// installed WebView reports no attributes.
Future<List<String>> webCookieLines(Uri url) async =>
    await _channel.invokeListMethod<String>('cookies', {'url': '$url'}) ??
    const [];

/// Android only: stores one `Set-Cookie` line. A refused line shows up when the
/// cookies are read back.
Future<void> setWebCookieLine(Uri url, String line) =>
    _channel.invokeMethod<void>('setCookie', {'url': '$url', 'line': line});
