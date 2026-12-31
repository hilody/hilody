import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../domain/translation/translation_status.dart';
import '../../../state/lyrics_choice_commands.dart' show lyricsClockProvider;
import '../../../state/reading/ai_reading_providers.dart';
import '../../../state/reading/reading_commands.dart';
import '../../../state/translation/translation_commands.dart';
import '../../../../plugins/state/plugin_store_providers.dart';
import '../../../state/translation/translation_credit_provider.dart';
import '../../../state/translation/translation_providers.dart';
import '../../../state/translation/translation_view.dart';
import 'translate_frame.dart';

/// How long a re-run may take to show up as a running job before nobody waits
/// for it any more.
const Duration retranslateStartWait = Duration(seconds: 5);

/// "Dịch lại".
void retranslateInBackground(
  BuildContext context,
  TranslateModalControl control,
) {
  final id = control.trackId;
  final l10n = AppLocalizations.of(context);
  _runAgain(
    context,
    control,
    view: trackTranslationProvider(id),
    run: (container) =>
        container.read(translationCommandsProvider).retranslate(id),
    done: (container, view) {
      final credit = container.read(translationCreditProvider(id));
      final installId = view.installId;
      final plugin = installId == null
          ? null
          : container.read(installedPluginProvider(installId)).value;
      // Never an empty name: the style, the plugin, else the modal's title.
      final named = [credit?.style, credit?.plugin, plugin?.name]
          .whereType<String>()
          .firstWhere(
            (n) => n.trim().isNotEmpty,
            orElse: () => l10n.lyricsTranslateTitle,
          );
      return l10n.lyricsTranslateRetranslated(named);
    },
  );
}

/// "Phiên âm lại" with the AI plugin [plugin].
void rerunReadingInBackground(
  BuildContext context,
  TranslateModalControl control,
  String plugin,
) {
  final id = control.trackId;
  final l10n = AppLocalizations.of(context);
  _runAgain(
    context,
    control,
    view: trackAiReadingProvider(id),
    run: (container) => container.read(readingCommandsProvider).rerun(id),
    done: (_, _) => l10n.lyricsReadingDone(plugin),
  );
}

/// Runs a saved result again: the modal stays open (progress and failure show
/// on its rows), the old result stays until the new one is there, and a snack
/// bar says when it is. The listener also keeps [view] watched until then, so
/// the run is not dropped if the modal goes away.
void _runAgain(
  BuildContext context,
  TranslateModalControl control, {
  required ProviderListenable<TranslationView> view,
  required void Function(ProviderContainer container) run,
  required String Function(ProviderContainer, TranslationView) done,
}) {
  final container = ProviderScope.containerOf(context, listen: false);
  // The app's messenger, for when the modal is gone by then.
  final messenger = ScaffoldMessenger.of(control.navigator.context);
  // A plugin or language picked mid-run shows an older saved row: only one
  // written since the tap means the run made something.
  final asked = container.read(lyricsClockProvider)();
  var started = false;
  Timer? guard;
  late final ProviderSubscription<TranslationView> sub;
  void end() {
    guard?.cancel();
    sub.close();
  }

  sub = container.listen(view, (_, next) {
    final status = next.status;
    if (status is StatusLoading && status.background) {
      started = true;
      return;
    }
    if (!started) return;
    end();
    // "Huỷ" brings the old row back: nothing was made.
    if (status is! StatusReady || (next.madeAt ?? 0) < asked) return;
    final host = control.toastContext;
    if (host != null && host.mounted && !control.isClosing) {
      KSheetToastHost.show(host, done(container, next));
    } else if (messenger.mounted) {
      showAppSnackBarOn(messenger, done(container, next));
    }
  });
  guard = Timer(retranslateStartWait, () {
    if (!started) end();
  });
  run(container);
}
