import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../foundation/format/size_text.dart';
import '../../../platform/state/web_view_provider.dart';
import '../../../plugins/domain/package/plugin_kind.dart';
import '../../../plugins/state/plugin_logs_provider.dart';
import '../../../plugins/state/plugin_run_info_provider.dart';
import '../../../plugins/state/plugin_store_providers.dart'
    show pluginConfigStatusProvider;
import '../../../plugins/state/plugin_run_provider.dart'
    show pluginPauseProvider;
import '../../settings/ui/soon_row.dart';
import '../plugin_paths.dart';
import 'cookie_dialog.dart';

final _log = Logger('plugins.page');

/// "Dữ liệu": what the plugin keeps and the way to its log. The own-storage
/// row is for every plugin, the saved-lyrics row for lyrics plugins and for
/// music sources whose manifest has a `music.lyrics` script; each
/// trash button asks first and is dimmed (not hidden) when there is nothing. The
/// track cache of music sources is not built yet and stays dimmed "Sắp có".
/// A plugin with a web page has the row of that site's cookies, where there
/// is a WebView.
class DataBlock extends ConsumerWidget {
  const DataBlock({
    super.key,
    required this.installId,
    required this.kind,
    this.webPage,
    this.viewOnly = false,
  });

  final String installId;
  final PluginKind? kind;
  final Uri? webPage;

  /// A music source without `music.stream`.
  final bool viewOnly;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final storage = ref.watch(pluginStorageBytesProvider(installId));
    // A lyrics plugin, or a music source whose manifest has a `music.lyrics` script.
    final hasLyrics =
        kind == PluginKind.lyrics ||
        (kind == PluginKind.streaming &&
            hasLyricsScript(
              ref.watch(pluginConfigStatusProvider(installId)).value,
            ));
    final lyrics = hasLyrics
        ? ref.watch(savedLyricsStatsProvider(installId))
        : null;
    // A pause starts when a run failed with a 429: that run just logged.
    ref.listen(
      pluginPauseProvider(installId),
      (_, _) => ref.invalidate(pluginLogSummaryProvider(installId)),
    );
    final log = ref.watch(pluginLogSummaryProvider(installId));
    final bytes = storage.value;
    final saved = lyrics?.value;
    return SetupSection(
      title: Text(l10n.pluginsPageData),
      children: [
        _DataRow(
          title: l10n.pluginsPageOwnStorage,
          value: bytes == null
              ? null
              : l10n.pluginsDataStorageValue(
                  // reuse-ok: byte-size: the sentence has its own KB and a quota
                  (bytes / 1024).ceil(),
                  pluginStorageQuotaKb,
                ),
          clearTooltip: l10n.pluginsDataClearStorageTooltip,
          // A failed read says nothing about what is there.
          canClear: storage.hasError || (bytes ?? 0) > 0,
          onClear: (deleting) => _clear(
            context,
            ref,
            title: l10n.pluginsDataClearStorageTitle,
            body: l10n.pluginsDataClearStorageBody,
            deleting: deleting,
            done: l10n.pluginsDataStorageCleared,
            run: ref.read(pluginDataOpsProvider).clearStorage,
          ),
        ),
        if (hasLyrics)
          _DataRow(
            title: l10n.pluginsPageSavedLyrics,
            value: saved == null
                ? null
                : saved.count > 0
                ? l10n.pluginsDataSavedLyricsValue(
                    saved.count,
                    formatBytes(saved.bytes, l10n.localeName),
                  )
                : saved.misses > 0
                ? l10n.pluginsDataSavedLyricsMisses(saved.misses)
                : l10n.pluginsDataSavedLyricsNone,
            clearTooltip: l10n.pluginsDataClearLyricsTooltip,
            canClear: lyrics!.hasError || (saved?.hasAny ?? false),
            onClear: (deleting) => _clear(
              context,
              ref,
              title: l10n.pluginsDataClearLyricsTitle,
              body: l10n.pluginsDataClearLyricsBody,
              deleting: deleting,
              done: l10n.pluginsDataLyricsCleared,
              run: ref.read(pluginDataOpsProvider).clearSavedLyrics,
            ),
          ),
        // A view-only source has no tracks to cache.
        if (kind == PluginKind.streaming && !viewOnly)
          SoonRow(
            icon: KIcons.musicFile,
            title: Text(l10n.pluginsPageTrackCache),
          ),
        if (webPage case final page? when ref.watch(webViewSupportedProvider))
          _CookieRow(url: page),
        SetupValueRow(
          title: Text(l10n.pluginsPageLog),
          value: Text(
            log.value == null
                ? ''
                : log.value!.errorsToday == 0
                ? l10n.pluginsDataLogNoErrors
                : l10n.pluginsDataLogSummary(
                    log.value!.errorsToday,
                    log.value!.total,
                  ),
          ),
          onTap: () async {
            await context.push(PluginPaths.pluginLogs(installId));
            if (!context.mounted) return;
            // The log may have been cleared or have grown meanwhile.
            ref.invalidate(pluginLogSummaryProvider(installId));
          },
        ),
      ],
    );
  }

  /// Asks, deletes, and says how it went. The messenger is taken before the
  /// dialog: the page may be gone when the delete ends.
  Future<void> _clear(
    BuildContext context,
    WidgetRef ref, {
    required String title,
    required String body,
    required String done,
    required Future<void> Function(String installId) run,
    required VoidCallback deleting,
  }) async {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final confirmLabel = l10n.pluginsDataClear;
    final failed = l10n.pluginsDataClearFailed;
    final ok = await confirmAction(
      context,
      title: title,
      message: body,
      confirmLabel: confirmLabel,
      destructive: true,
    );
    if (!ok) return;
    deleting();
    var succeeded = true;
    try {
      await run(installId);
    } on Object catch (e) {
      // The type only: the message could carry what the plugin stored.
      _log.warning('clearing plugin data failed: ${e.runtimeType}');
      succeeded = false;
    }
    showAppSnackBarOn(messenger, succeeded ? done : failed);
  }
}

/// The site and how many cookies it has; a tap edits them. Values are never
/// shown here.
class _CookieRow extends ConsumerStatefulWidget {
  const _CookieRow({required this.url});

  final Uri url;

  @override
  ConsumerState<_CookieRow> createState() => _CookieRowState();
}

class _CookieRowState extends ConsumerState<_CookieRow> {
  /// The box opens only after the cookies are read: no second one meanwhile.
  bool _opening = false;

  Future<void> _open() async {
    if (_opening) return;
    _opening = true;
    try {
      await showCookieDialog(context, ref, widget.url);
    } finally {
      _opening = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final url = widget.url;
    final l10n = AppLocalizations.of(context);
    final count = ref.watch(siteCookiesProvider(url)).value?.length;
    return SetupValueRow(
      title: Text(l10n.pluginsCookie),
      value: Text(switch (count) {
        null => url.host,
        0 => l10n.pluginsCookieNone(url.host),
        _ => l10n.pluginsCookieCount(url.host, count),
      }),
      onTap: () => unawaited(_open()),
    );
  }
}

/// A static row of the block: title, the value under it, a trash button at
/// the end. [value] is null while it is still being read.
class _DataRow extends StatefulWidget {
  const _DataRow({
    required this.title,
    required this.value,
    required this.clearTooltip,
    required this.canClear,
    required this.onClear,
  });

  final String title;
  final String? value;
  final String clearTooltip;
  final bool canClear;

  /// Asks and deletes; calls `deleting` once the user has said yes.
  final Future<void> Function(VoidCallback deleting) onClear;

  @override
  State<_DataRow> createState() => _DataRowState();
}

class _DataRowState extends State<_DataRow> {
  bool _busy = false;

  Future<void> _press() async {
    await widget.onClear(() {
      if (mounted) setState(() => _busy = true);
    });
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final value = widget.value;
    return SetupRowFrame(
      title: Text(widget.title),
      subtitle: value == null ? null : Text(value),
      trailing: KIconButton(
        icon: KIcons.delete,
        tooltip: widget.clearTooltip,
        onPressed: widget.canClear && !_busy ? _press : null,
      ),
    );
  }
}
