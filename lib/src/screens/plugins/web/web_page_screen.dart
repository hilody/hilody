part of 'web_page_host.dart';

/// Top bar, page and bottom pill of the web page [WebPageHost] holds.
class WebPageView extends StatelessWidget {
  const WebPageView._(this._host);

  static const double _progressHeight = 3;

  final WebPageHostState _host;

  @override
  Widget build(BuildContext context) {
    // A page that died minimised has no session until it is opened again.
    if (_host._session == null) return const SizedBox.expand();
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    // While the data goes the screen shows a blank page that is loading.
    final clearing = _host._next != null;
    final state = clearing
        ? const WebViewState(loading: true)
        : _host._session!.state;
    final url = _host._shown;
    final bar = AppBar(
      automaticallyImplyLeading: false,
      titleSpacing: 0,
      shape: Border(bottom: BorderSide(color: scheme.outlineVariant)),
      leading: KIconButton(
        icon: KIcons.close,
        tooltip: l10n.pluginsWebClose,
        busy: _host._leaving != null,
        onPressed: () => unawaited(_host._leave()),
      ),
      title: WebAddressBar(
        url: url,
        secure:
            url.isScheme('https') && state.error != WebErrorKind.certificate,
        editing: _host._editing,
        focusNode: _host._addressFocus,
        onEdit: clearing ? null : _host._edit,
        onSubmit: _host._submit,
        onDone: _host._stopEditing,
      ),
      actionsPadding: const EdgeInsets.only(right: KSpace.x1),
      actions: [
        KIconButton(
          // reuse-ok: more-button: disabled while the data goes
          icon: KIcons.moreVert,
          tooltip: l10n.pluginsWebMenu,
          onPressed: clearing ? null : _host._openMenu,
        ),
      ],
    );
    final system = MediaQuery.viewPaddingOf(context).bottom;
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    // A tear-off of the host: the listener registers once and keeps its turn.
    return BackButtonListener(
      onBackButtonPressed: _host._onBack,
      child: KModalEscScope(
        onDismiss: _host._back,
        child: Scaffold(
          // A pull down on the top bar closes the page. The bar counts as
          // part of the address field, or that pull would first end the edit
          // and then close the page.
          appBar: PreferredSize(
            preferredSize: bar.preferredSize,
            child: TextFieldTapRegion(
              child: KPullArea(onStart: _host._startDrag, child: bar),
            ),
          ),
          extendBody: true,
          body: Builder(
            builder: (context) {
              // The height of the pill and its margin (extendBody).
              final bar = MediaQuery.paddingOf(context).bottom;
              // The page ends at the system bar or the keyboard, not at the
              // pill: it runs under it. extendBody would also put its end
              // behind a keyboard taller than the pill.
              final shown = math.max(keyboard, system);
              return ColoredBox(
                color: scheme.surface,
                child: Padding(
                  padding: EdgeInsets.only(
                    bottom: bar - math.max(keyboard, bar) + shown,
                  ),
                  child: _body(
                    context,
                    state,
                    url,
                    covered: math.max(0, bar - shown),
                  ),
                ),
              );
            },
          ),
          bottomNavigationBar: WebPagePill(
            onBack: state.canGoBack
                ? () => unawaited(_host._session!.goBack())
                : null,
            onForward: state.canGoForward
                ? () => unawaited(_host._session!.goForward())
                : null,
            onShare: clearing ? null : () => unawaited(_host._share(url)),
            openInApp: OpenInAppButton(
              openerId: _host._installId,
              url:
                  state.loading ||
                      state.error != null ||
                      state.errorPage ||
                      state.processGone
                  ? null
                  : state.url,
              onPick: _host._pick,
            ),
            onOpenBrowser: clearing
                ? null
                : () => unawaited(_host._openBrowser(url)),
          ),
        ),
      ),
    );
  }

  /// [covered]: how much of the foot lies under the pill.
  Widget _body(
    BuildContext context,
    WebViewState state,
    Uri url, {
    required double covered,
  }) {
    final error = state.error;
    return Stack(
      fit: StackFit.expand,
      children: [
        // A page that has drawn nothing yet is white, as a browser's.
        const ColoredBox(color: Colors.white),
        ExcludeSemantics(
          excluding: error != null || state.errorPage,
          // A builder: the ticker mode that counts is the one inside the sheet.
          child: Builder(
            builder: (context) => PlatformWebView(
              session: _host._session!,
              // Only once it has shrunk, so that it draws while it moves. A
              // page behind a full route (the chat) stops too: it has no
              // ticker there and would never finish shrinking.
              paused: !TickerMode.valuesOf(context).enabled,
            ),
          ),
        ),
        if (_host._next != null) const ColoredBox(color: Colors.white),
        if (error != null)
          WebErrorView(
            bottomInset: covered,
            kind: error,
            host: webHostLabel(url),
            offline:
                _host.ref.read(networkCostProvider).current ==
                NetworkCostLevel.offline,
            onRetry: _host._reload,
            onOpenBrowser: () => unawaited(_host._openBrowser(url)),
          )
        else if (state.errorPage)
          const ColoredBox(color: Colors.white),
        if (state.loading)
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: KProgressBar(
              value: state.progress / 100,
              thickness: _progressHeight,
              semanticLabel: AppLocalizations.of(context).pluginsWebLoading,
            ),
          ),
      ],
    );
  }
}
