import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../ai/state/chat_core_provider.dart';
import '../../platform/domain/setting.dart';
import '../../platform/state/settings_providers.dart';

/// What the desktop shell's right panel shows. One at a time.
enum RightPanelKind { closed, queue, chat }

/// Last state of the right panel, restored at the next launch.
final Setting<RightPanelKind> rightPanelSetting = Setting<RightPanelKind>(
  'shell.right_panel',
  RightPanelKind.closed,
  decode: (json) {
    if (json is String) {
      for (final k in RightPanelKind.values) {
        if (k.name == json) return k;
      }
    }
    throw FormatException('Unknown right panel: $json');
  },
  encode: (v) => v.name,
);

final rightPanelSettingProvider = settingNotifierProvider(rightPanelSetting);

/// Opens and closes the right panel and remembers the state.
class RightPanel extends Notifier<RightPanelKind> {
  /// A remembered chat panel shows closed without a chat engine; the saved
  /// value is left as it is.
  @override
  RightPanelKind build() {
    final saved = ref.read(rightPanelSettingProvider);
    return _canShow(saved) ? saved : RightPanelKind.closed;
  }

  bool _canShow(RightPanelKind kind) =>
      kind != RightPanelKind.chat || ref.read(chatCoreProvider) != null;

  /// Shows [kind]; nothing for the chat without a chat engine.
  void show(RightPanelKind kind) {
    if (state == kind || !_canShow(kind)) return;
    state = kind;
    unawaited(ref.read(rightPanelSettingProvider.notifier).set(kind));
  }

  /// Opens [kind], or closes the panel when [kind] is already showing.
  void toggle(RightPanelKind kind) =>
      show(state == kind ? RightPanelKind.closed : kind);

  void close() => show(RightPanelKind.closed);
}

final rightPanelProvider = NotifierProvider<RightPanel, RightPanelKind>(
  RightPanel.new,
);
