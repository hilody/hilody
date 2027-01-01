import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../platform/domain/web_cookies.dart';
import '../../../platform/state/web_view_provider.dart';
import '../../../plugins/state/web_session_provider.dart';
import '../web/web_page_host.dart';

final _log = Logger('plugins.cookies');

/// The box with every cookie of the site of [url] as one text. Only "Lưu"
/// writes; an emptied box and "Xoá hết" ask first.
Future<void> showCookieDialog(
  BuildContext context,
  WidgetRef ref,
  Uri url,
) async {
  final l10n = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final store = ref.read(webCookieStoreProvider);
  // The row may be gone when the box closes.
  final container = ProviderScope.containerOf(context, listen: false);
  final webPage = WebPageHost.maybeOf(context);
  List<WebCookie> cookies;
  try {
    cookies = await readSiteCookies(store, url);
  } on Object catch (e) {
    // The type only, here and below: the message could carry a value.
    _log.warning('reading cookies failed: ${e.runtimeType}');
    showAppSnackBarOn(messenger, l10n.pluginsCookieReadFailed);
    return;
  }
  if (!context.mounted) return;
  await showKDialog<void>(
    context,
    builder: (_) => _CookieDialog(
      store: store,
      url: url,
      cookies: cookies,
      // The next sign-in may be another account.
      onClearAll: () async {
        // A minimised page lives on and would write its cookies back.
        await webPage?.close();
        await container.read(webSessionProvider.notifier).revokeSite(url.host);
      },
    ),
  );
  container.invalidate(siteCookiesProvider(url));
}

class _CookieDialog extends StatefulWidget {
  const _CookieDialog({
    required this.store,
    required this.url,
    required this.cookies,
    required this.onClearAll,
  });

  final WebCookieStore store;
  final Uri url;
  final List<WebCookie> cookies;
  final Future<void> Function() onClearAll;

  @override
  State<_CookieDialog> createState() => _CookieDialogState();
}

class _CookieDialogState extends State<_CookieDialog>
    with KModalCloseOnce<_CookieDialog> {
  late final _text = TextEditingController(text: formatCookies(widget.cookies));
  final _busy = ValueNotifier(false);
  bool _failed = false;

  /// Names an earlier, failed save may have written.
  final _tried = <String>{};

  @override
  void dispose() {
    _busy.dispose();
    _text.dispose();
    super.dispose();
  }

  Future<void> _run(Future<bool> Function() action) async {
    setState(() {
      _busy.value = true;
      _failed = false;
    });
    var done = false;
    try {
      done = await action();
    } on Object catch (e) {
      _log.warning('changing cookies failed: ${e.runtimeType}');
    }
    if (!mounted) return;
    if (done) {
      requestModalClose(null);
      return;
    }
    setState(() {
      _busy.value = false;
      _failed = true;
    });
  }

  Future<void> _clear() async {
    final l10n = AppLocalizations.of(context);
    final ok = await confirmAction(
      context,
      title: l10n.pluginsCookieClearTitle,
      message: l10n.pluginsCookieClearBody(widget.url.host),
      confirmLabel: l10n.pluginsDataClear,
      cancelLabel: l10n.pluginsCancel,
      destructive: true,
    );
    if (!ok || !mounted) return;
    // A failed clear may have taken cookies: the next Save writes them back.
    _tried.addAll([
      for (final c in widget.cookies)
        if (c.name.isNotEmpty) c.name,
    ]);
    // Before the delete: a failed one still leaves no session allowed.
    await _run(() async {
      await widget.onClearAll();
      return clearSiteData(widget.store, widget.url);
    });
  }

  Future<void> _save(List<(String, String)> after) async {
    if (after.isEmpty) return _clear();
    await _run(() async {
      // Before and after: a run started during the write may send either set.
      WebSessionNotifier.cookiesReplaced();
      try {
        return await saveSiteCookies(
          widget.store,
          widget.url,
          before: [
            for (final c in widget.cookies)
              if (c.name.isNotEmpty) (c.name, c.value.trim()),
          ],
          after: after,
          now: DateTime.now(),
          tried: _tried,
        );
      } finally {
        WebSessionNotifier.cookiesReplaced();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return KBusyModalScope(
      busy: _busy,
      child: ListenableBuilder(
        listenable: _text,
        builder: (context, _) {
          final busy = _busy.value;
          final pairs = parseCookies(_text.text);
          final nothing = widget.cookies.isEmpty;
          return KInputDialog(
            busy: busy,
            scrollable: true,
            title: Text(l10n.pluginsCookie),
            content: KTextFieldRow(
              rows: 6,
              verbatim: true,
              label: widget.url.host,
              hint: l10n.pluginsCookieHint,
              controller: _text,
              enabled: !busy,
              error: pairs == null
                  ? l10n.pluginsCookieFormat
                  : _failed
                  ? l10n.pluginsCookieFailed
                  : null,
              onChanged: (_) => setState(() => _failed = false),
            ),
            actionsAlignment: MainAxisAlignment.spaceBetween,
            actions: [
              TextButton(
                // Never off for an empty jar: a site may keep localStorage only.
                onPressed: busy ? null : _clear,
                child: Text(l10n.pluginsCookieClearAll),
              ),
              OverflowBar(
                spacing: KSpace.x2,
                children: [
                  TextButton(
                    onPressed: busy
                        ? null
                        : () => Navigator.of(context).maybePop(),
                    child: Text(l10n.pluginsCancel),
                  ),
                  FilledButton(
                    onPressed: busy || pairs == null || pairs.isEmpty && nothing
                        ? null
                        : () => _save(pairs),
                    child: Text(l10n.pluginsCookieSave),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}
