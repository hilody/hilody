import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../../platform/domain/setting.dart';
import '../../../platform/state/settings_providers.dart';

final _log = Logger('online.match');

/// Settings key `online.infoNoteClosed`: the view-only sources whose note the
/// user closed.
final Setting<List<String>> onlineInfoNoteClosedSetting = Setting(
  'online.infoNoteClosed',
  const [],
  decode: (json) => json is List
      ? [...json.whereType<String>()]
      : throw const FormatException('not a list'),
  encode: (ids) => ids,
);

class OnlineInfoNoteClosed extends SettingNotifier<List<String>> {
  OnlineInfoNoteClosed() : super(onlineInfoNoteClosedSetting);

  void close(String installId) {
    if (!state.contains(installId)) _write([...state, installId]);
  }

  /// Drops the sources that are no longer [installed].
  void keepOnly(Set<String> installed) {
    final kept = [...state.where(installed.contains)];
    if (kept.length != state.length) _write(kept);
  }

  void _write(List<String> ids) => unawaited(
    set(ids).catchError((Object e) {
      _log.warning('Saving the closed note failed: ${e.runtimeType}');
    }),
  );
}

final onlineInfoNoteClosedProvider =
    NotifierProvider<OnlineInfoNoteClosed, List<String>>(
      OnlineInfoNoteClosed.new,
    );
