part of 'web_page_host.dart';

/// Top bar, page and bottom pill of the web page [WebPageHost] holds.
class WebPageView extends StatelessWidget {
  const WebPageView._(this._host);

  static const double _progressHeight = 3;

  /// The top bar in full, and folded to the host's line.
  static const double _barHeight = kToolbarHeight;
  static const double _foldedHeight = 28;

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
    final system = MediaQuery.viewPaddingOf(context).bottom;
    final status = MediaQuery.paddingOf(context).top;
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    // The page keeps the size it has under the folded bar and is only moved
    // down by the rest while the bar is in full: it is never laid out again.
    // With the keyboard or a screen reader nothing folds, so it just fits.
    final travel = keyboard > 0 || MediaQuery.accessibleNavigationOf(context)
        ? 0.0
        : _barHeight - _foldedHeight;
    // A tear-off of the host: the listener registers once and keeps its turn.
    return BackButtonListener(
      onBackButtonPressed: _host._onBack,
      child: KModalEscScope(
        onDismiss: _host._back,
        child: WebPageFold(
          folded: _host._folded,
          builder: (context, fold) => Scaffold(
            // The bar's slot stays as high as the full bar; folded, the bar
            // draws less of it and the page shows under the rest.
            extendBodyBehindAppBar: true,
            appBar: PreferredSize(
              preferredSize: const Size.fromHeight(_barHeight),
              child: _bar(context, fold, state, url, clearing: clearing),
            ),
            extendBody: true,
            body: Builder(
              builder: (context) {
                // The height of the pill and its margin (extendBody).
                final bar = MediaQuery.paddingOf(context).bottom;
                // The page runs under the pill and ends at the system bar or
                // the keyboard. The body already ends at a keyboard taller
                // than the pill.
                final shown = keyboard > bar ? 0.0 : math.max(keyboard, system);
                return ColoredBox(
                  color: scheme.surface,
                  child: Padding(
                    padding: EdgeInsets.only(
                      top: status + _barHeight - travel,
                      bottom: shown,
                    ),
                    // Cut at the system bar, past which the page reaches.
                    child: ClipRect(
                      child: AnimatedBuilder(
                        animation: fold,
                        builder: (_, child) => Transform.translate(
                          offset: Offset(0, travel * (1 - fold.value)),
                          child: child,
                        ),
                        child: _body(
                          context,
                          state,
                          url,
                          covered: math.max(0, bar - shown) + travel,
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
            // Slides off where it stands: its slot, and so the page and the
            // place of a toast, stay.
            bottomNavigationBar: AnimatedBuilder(
              animation: fold,
              builder: (_, child) => Visibility(
                visible: fold.value < 1,
                maintainSize: true,
                maintainAnimation: true,
                maintainState: true,
                child: FractionalTranslation(
                  translation: Offset(0, fold.value),
                  child: _Away(away: _host._folded, child: child!),
                ),
              ),
              child: WebPagePill(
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
        ),
      ),
    );
  }

  /// ✕, the address and ⋮; folded, the host alone, tapped to unfold. A pull
  /// down on either closes the page.
  Widget _bar(
    BuildContext context,
    Animation<double> fold,
    WebViewState state,
    Uri url, {
    required bool clearing,
  }) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final secure =
        url.isScheme('https') && state.error != WebErrorKind.certificate;
    final close = KIconButton(
      icon: KIcons.close,
      tooltip: l10n.pluginsWebClose,
      busy: _host._leaving != null,
      onPressed: () => unawaited(_host._leave()),
    );
    final address = WebAddressBar(
      url: url,
      secure: secure,
      editing: _host._editing,
      focusNode: _host._addressFocus,
      onEdit: clearing ? null : _host._edit,
      onSubmit: _host._submit,
      onDone: _host._stopEditing,
    );
    final menu = KIconButton(
      // reuse-ok: more-button: disabled while the data goes
      icon: KIcons.moreVert,
      tooltip: l10n.pluginsWebMenu,
      onPressed: clearing ? null : _host._openMenu,
    );
    void unfold() => _host._folded.value = false;
    return AnimatedBuilder(
      animation: fold,
      builder: (context, _) {
        final t = fold.value;
        final folded = _host._folded.value;
        Widget button(Widget child) => Opacity(
          opacity: 1 - t,
          child: _Away(away: _host._folded, child: child),
        );
        final height = lerpDouble(_barHeight, _foldedHeight, t)!;
        // Less than the slot: what is left over takes no touch.
        return Align(
          alignment: Alignment.topCenter,
          child: SizedBox(
            height: MediaQuery.paddingOf(context).top + height,
            // The bar counts as part of the address field, or a pull down
            // would first end the edit and then close the page.
            child: TextFieldTapRegion(
              child: KPullArea(
                onStart: _host._startDrag,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  excludeFromSemantics: true,
                  onTap: folded ? unfold : null,
                  child: AppBar(
                    automaticallyImplyLeading: false,
                    titleSpacing: 0,
                    toolbarHeight: height,
                    shape: Border(
                      bottom: BorderSide(color: scheme.outlineVariant),
                    ),
                    leading: button(close),
                    title: folded
                        ? WebHostLine(url: url, secure: secure, onTap: unfold)
                        : address,
                    actionsPadding: const EdgeInsets.only(right: KSpace.x1),
                    actions: [button(menu)],
                  ),
                ),
              ),
            ),
          ),
        );
      },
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
          child: WebPageFoldArea(
            enabled: _host._canFold,
            onFold: (folded) => _host._folded.value = folded,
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

/// Out of touch and focus while [away]. What is faded out or not drawn is
/// already out of a screen reader's reach.
class _Away extends StatelessWidget {
  const _Away({required this.away, required this.child});

  final ValueListenable<bool> away;
  final Widget child;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: away,
    builder: (_, away, child) => IgnorePointer(
      ignoring: away,
      child: ExcludeFocus(excluding: away, child: child!),
    ),
    child: child,
  );
}
