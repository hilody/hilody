import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../../platform/domain/setting.dart';
import '../../../platform/state/settings_providers.dart';

final _log = Logger('online.match');

/// Settings key `online.infoNoteClosed`: the view-only installs whose note the
/// user closed, as [infoNoteId].
final Setting<List<String>> onlineInfoNoteClosedSetting = Setting(
  'online.infoNoteClosed',
  const [],
  decode: (json) => json is List
      ? [...json.whereType<String>()]
      : throw const FormatException('not a list'),
  encode: (ids) => ids,
);

/// One install of a source: installing it again shows its note again, also
/// when nothing saw it gone.
String infoNoteId(String installId, int installedAt) =>
    installedAt < 0 ? '$installId@$installedAt' : installId;

class OnlineInfoNoteClosed extends SettingNotifier<List<String>> {
  OnlineInfoNoteClosed() : super(onlineInfoNoteClosedSetting);

  void close(String id) {
    if (!state.contains(id)) _write([...state, id]);
  }

  /// Drops the sources that are no longer [installed].
  void keepOnly(Set<String> installed) {
    final kept = [
      for (final id in state)
        if (installed.contains(id.split('@').first)) id,
    ];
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
