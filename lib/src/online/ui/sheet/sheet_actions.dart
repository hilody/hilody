import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../plugins/domain/install/free_rule.dart';
import '../../../plugins/domain/plugin_page_location.dart';
import '../../state/source/cloud_kind_setting.dart';
import '../../state/source/online_source_prefs_provider.dart';
import '../../state/source/online_sources_provider.dart';
import '../cloud/cloud_kinds.dart';
import '../states/online_clock.dart';
import '../states/online_plugin_links.dart';
import 'sheet_result.dart';
import 'source_hold.dart';

/// What a tap in the sources sheet does. [context] is below the sheet's own
/// `ScaffoldMessenger`, so a toast shows inside the sheet, above the scrim.
class SheetActions {
  SheetActions(this.context, this.ref, {required this.opener});

  final BuildContext context;
  final WidgetRef ref;

  /// The page under the sheet.
  final BuildContext opener;

  /// The sheet is leaving (an action, Back, Esc or the scrim): a tap that
  /// still arrives does nothing, so nothing below the sheet is popped.
  bool get _closing =>
      !context.mounted || !(ModalRoute.of(context)?.isCurrent ?? false);

  /// A tap on a source row: the current one just closes (clearing any active
  /// cloud kind when returning to it), a locked or refused one explains the
  /// Free limit and the sheet stays, any other becomes the current source.
  void pick(String id) {
    if (_closing) return;
    final view = ref.read(onlineSourcesProvider).value;
    final row = view?.rows.where((r) => r.installId == id).firstOrNull;
    if (view == null || row == null) return;
    final cloudActive = ref.read(activeCloudSourceProvider) != null;
    if (row.isCurrent && !cloudActive) return _close(SourcesSheetResult.closed);
    if (row.locked) return _freeLine();
    if (row.isCurrent) {
      unawaited(ref.read(cloudKindSettingProvider.notifier).clear());
      return _close(SourcesSheetResult.closed);
    }
    final applied = ref
        .read(onlineSourcePrefsProvider.notifier)
        .pick(
          from: view.currentId,
          to: id,
          now: ref.read(onlineClockProvider)(),
        );
    if (!applied) return _freeLine();
    if (cloudActive) {
      unawaited(ref.read(cloudKindSettingProvider.notifier).clear());
    }
    _close(SourcesSheetResult.closed);
  }

  /// A tap on an implemented cloud kind: selects it as the active source of
  /// the Online tab without touching plugin streaming slots, then closes.
  void pickCloud(CloudKind kind) {
    if (_closing) return;
    unawaited(ref.read(cloudKindSettingProvider.notifier).select(kind.name));
    _close(SourcesSheetResult.closed);
  }

  void togglePin(String id) {
    if (_closing) return;
    ref.read(onlineSourcePrefsProvider.notifier).togglePin(id);
  }

  void openPluginPage(String id) =>
      _navigate(pluginPageLocation(id, section: pluginPageConfigSection));

  void openWeb(String id, Uri url) {
    final open = ref.read(onlineWebPageProvider);
    if (_closing || open == null) return;
    _close(SourcesSheetResult.navigated);
    if (opener.mounted) open(opener, installId: id, url: url);
  }

  void openStore() => _navigate(onlineStreamingStoreLocation);

  void openCloudPage(String location) => _navigate(location);

  void close() {
    if (!_closing) _close(SourcesSheetResult.closed);
  }

  void _freeLine() => showAppSnackBar(
    context,
    AppLocalizations.of(context).onlineSourcesFreeLine(freeStreamingLimit),
  );

  void _close(SourcesSheetResult result) {
    Navigator.of(context).pop(result);
  }

  /// The router is taken before the pop: the sheet's context is gone after it.
  void _navigate(String location) {
    if (_closing) return;
    final router = GoRouter.of(context);
    _close(SourcesSheetResult.navigated);
    router.push<void>(location);
  }
}
