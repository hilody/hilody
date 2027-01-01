import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../platform/domain/setting.dart';
import '../../platform/state/device_id_provider.dart';
import '../../platform/state/settings_providers.dart';
import '../domain/run/web_session.dart';
import 'plugin_store_providers.dart';

final _log = Logger('plugins.webSession');

/// By install id. A value of the wrong shape reads as nothing allowed, and so
/// does one switched on elsewhere: settings travel to a new phone or come back
/// from a backup, the id of [device] does not.
Map<String, WebSessionGrant> decodeWebSessions(
  Object? json,
  String Function() device,
) {
  if (json is! Map) throw const FormatException('not a map');
  return {
    for (final MapEntry(:key, :value) in json.entries)
      if (value
          case {
            'at': final int at,
            'host': final String host,
            'device': final String on,
          }
          when key is String && on == device())
        key: (installedAt: at, host: host),
  };
}

/// Settings key `plugins.webSession`. [device] is only asked when there is a
/// permission to read or write.
Setting<Map<String, WebSessionGrant>> webSessionSetting(
  String Function() device,
) => Setting(
  'plugins.webSession',
  const {},
  decode: (json) => decodeWebSessions(json, device),
  encode: (grants) => {
    for (final MapEntry(:key, :value) in grants.entries)
      key: {'at': value.installedAt, 'host': value.host, 'device': device()},
  },
);

// shortcut: the last two labels, so all of `co.uk` is one site and more is
// turned off than was cleared; take a public suffix list if that bothers.
String _siteOf(String host) {
  final labels = host.split('.');
  return labels.skip(labels.length > 2 ? labels.length - 2 : 0).join('.');
}

class WebSessionNotifier extends SettingNotifier<Map<String, WebSessionGrant>> {
  factory WebSessionNotifier() {
    late final WebSessionNotifier notifier;
    return notifier = WebSessionNotifier._(
      webSessionSetting(() => notifier.ref.read(deviceIdProvider)),
    );
  }

  WebSessionNotifier._(super.setting);

  static int _revocations = 0;

  /// How many times permissions were taken back or cookies replaced in this
  /// process. It only rises, so a cache space named with it is never opened
  /// again.
  static int get revocations => _revocations;

  /// The user wrote cookies by hand, maybe of another account. Permissions stay.
  static void cookiesReplaced() => _revocations++;

  /// Plugins that are gone drop out here; an unknown list drops nothing.
  Future<void> allow(String installId, WebSessionGrant grant) {
    final installed = ref.read(installedPluginsProvider).value;
    final ids = installed == null
        ? null
        : {for (final r in installed) r.installId};
    return _save({
      for (final e in state.entries)
        if (ids == null || ids.contains(e.key)) e.key: e.value,
      installId: grant,
    });
  }

  Future<void> revoke(String installId) =>
      _revokeWhere((id, _) => id == installId);

  /// The cookies of [host]'s site were cleared (Android clears the whole
  /// registrable domain): the next sign-in may be another account.
  Future<void> revokeSite(String host) {
    final site = _siteOf(host);
    return _revokeWhere((_, grant) => _siteOf(grant.host) == site);
  }

  Future<void> revokeAll() => _revokeWhere((_, _) => true);

  Future<void> _revokeWhere(bool Function(String, WebSessionGrant) gone) {
    final next = {
      for (final e in state.entries)
        if (!gone(e.key, e.value)) e.key: e.value,
    };
    if (next.length == state.length) return Future.value();
    _revocations++;
    return _saveNow(next);
  }

  /// A permission taken back reaches the disk at once: a killed app must not
  /// open with it again.
  Future<void> _saveNow(Map<String, WebSessionGrant> next) async {
    final store = ref.read(settingsStoreProvider);
    await _save(next);
    try {
      await store.flush();
    } on Object catch (e) {
      // Never thrown on: an install that revokes must not fail for this.
      _log.warning('Flushing the web sign-in choice failed: ${e.runtimeType}');
    }
  }

  Future<void> _save(Map<String, WebSessionGrant> next) async {
    try {
      await set(next);
    } on Object catch (e) {
      _log.warning('Saving the web sign-in choice failed: ${e.runtimeType}');
    }
  }
}

final webSessionProvider =
    NotifierProvider<WebSessionNotifier, Map<String, WebSessionGrant>>(
      WebSessionNotifier.new,
    );
