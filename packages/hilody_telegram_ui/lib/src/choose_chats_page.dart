import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'account_strings.dart';
import 'parts.dart';

/// One page of the account's chats; a null token asks for the first.
typedef ReadChats = Future<Result<CloudFolderPage, SourceError>> Function(
  String? token,
  CancelToken cancel,
);

/// Choosing channels and groups of an account to add to the Library. The list
/// keeps the order of the source and is read as it is scrolled.
class ChooseChatsPage extends StatefulWidget {
  const ChooseChatsPage({
    super.key,
    required this.accountName,
    required this.read,
    required this.added,
    required this.add,
    required this.row,
    required this.afterSignIn,
    required this.onDone,
    this.fold = _lower,
    this.now = DateTime.now,
  });

  final String accountName;
  final ReadChats read;

  /// The keys that are in the Library.
  final ValueListenable<Set<String>> added;

  /// Adds one chat; throws when it could not.
  final Future<void> Function(String key, String name) add;

  /// How the row of a chat looks; an empty detail draws no second line.
  final ({IconData icon, String detail}) Function(String key) row;

  /// The page follows a sign-in: it is skipped, not cancelled.
  final bool afterSignIn;

  /// Closes the page.
  final VoidCallback onDone;

  /// What the search compares: a name and the query both go through it.
  final String Function(String) fold;
  final DateTime Function() now;

  static String _lower(String s) => s.toLowerCase();

  @override
  State<ChooseChatsPage> createState() => _ChooseChatsPageState();
}

class _ChooseChatsPageState extends State<ChooseChatsPage> {
  final _cancel = CancelToken();
  final _search = TextEditingController();
  final _chats = <String, CloudFolder>{};
  final _picked = <String>{};

  /// Added by this page, whether or not [ChooseChatsPage.added] says so yet.
  final _done = <String>{};

  /// Null before the first page and after the last.
  String? _next;
  bool _readAny = false;
  bool _loading = false;
  bool _adding = false;
  bool _left = false;
  SourceError? _error;
  DateTime? _retryAt;
  Timer? _retry;

  bool get _more => !_readAny || _next != null;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _retry?.cancel();
    _cancel.cancel();
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (_loading || !_more || !mounted) return;
    _retry?.cancel();
    setState(() {
      _loading = true;
      _error = null;
      _retryAt = null;
    });
    Result<CloudFolderPage, SourceError> result;
    try {
      result = await widget.read(_next, _cancel);
    } on Object {
      result = const Err(SourceError(SourceErrorKind.protocol));
    }
    if (!mounted) return;
    setState(() {
      _loading = false;
      switch (result) {
        case Ok(:final value):
          _readAny = true;
          _next = value.nextPageToken;
          for (final chat in value.folders) {
            _chats[chat.id] = chat;
          }
        case Err(:final error):
          _error = error;
          final wait = error.retryAfter;
          if (error.kind == SourceErrorKind.rateLimited && wait != null) {
            _retryAt = widget.now().add(wait);
            _retry = Timer(wait, _load);
          }
      }
    });
  }

  void _toggle(String key) => setState(() {
    if (!_picked.remove(key)) _picked.add(key);
  });

  Future<void> _add(List<CloudFolder> chats) async {
    if (_adding) return;
    setState(() => _adding = true);
    var done = 0;
    for (final chat in chats) {
      // Left: what runs ends, nothing new starts.
      if (_left || !mounted) return;
      try {
        // It may have come into the Library since the button was pressed.
        if (!widget.added.value.contains(chat.id)) {
          await widget.add(chat.id, chat.name);
        }
      } on Object {
        if (!mounted) return;
        setState(() => _adding = false);
        showAppSnackBar(
          context,
          TelegramStrings.of(context).addedSome(done, chats.length),
        );
        return;
      }
      done++;
      if (!mounted) return;
      setState(() {
        _done.add(chat.id);
        _picked.remove(chat.id);
      });
    }
    if (!_left && mounted) widget.onDone();
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: widget.added,
    builder: (context, added, _) => ListenableBuilder(
      listenable: _search,
      builder: (context, _) => _page(context, {...added, ..._done}),
    ),
  );

  Widget _page(BuildContext context, Set<String> had) {
    final s = TelegramStrings.of(context);
    final theme = Theme.of(context);
    final query = widget.fold(_search.text.trim());
    final shown = [
      for (final chat in _chats.values)
        if (query.isEmpty || widget.fold(chat.name).contains(query)) chat,
    ];
    final chosen = [
      for (final chat in _chats.values)
        if (_picked.contains(chat.id) && !had.contains(chat.id)) chat,
    ];
    final title = s.addToLibrary;

    final count = Semantics(
      liveRegion: true,
      child: Text(s.picked(chosen.length)),
    );
    final buttons = [
      TextButton(
        onPressed: () {
          _left = true;
          widget.onDone();
        },
        child: Text(widget.afterSignIn ? s.skip : s.cancel),
      ),
      FilledButton(
        onPressed: chosen.isEmpty || _adding ? null : () => _add(chosen),
        child: KBusyLabel(
          busy: _adding,
          child: Text(s.addItems(chosen.length)),
        ),
      ),
    ];
    // Beside a note the labels are squeezed at big text: there the count is
    // one more thing in the row.
    final big = isBigText(MediaQuery.textScalerOf(context));
    final footer = PickerFooter(
      note: big ? null : count,
      buttons: big
          ? [count, ...buttons]
          : [
              Wrap(
                alignment: WrapAlignment.end,
                spacing: KSpace.x2,
                children: buttons,
              ),
            ],
    );

    final list = KPage.slivers(
      slivers: [
        SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              KDetailTitle(
                title,
                style: theme.textTheme.headlineMedium!.copyWith(
                  fontWeight: FontWeight.w700,
                ),
                maxLines: 2,
              ),
              Text(
                '${s.telegram} · ${widget.accountName}',
                style: theme.textTheme.titleSmall!.copyWith(
                  color: theme.colorScheme.primary,
                ),
              ),
              const KGap(KSpace.x4),
              Text(s.chooseIntro),
              const KGap(KSpace.x3),
              KFilterField(
                controller: _search,
                hint: s.searchChats,
                persistent: true,
                onClose: () {},
              ),
              if (query.isNotEmpty && _more) ...[
                const KGap(KSpace.x2),
                Text(s.searchLoadedOnly, style: theme.textTheme.bodySmall),
              ],
              const KGap(KSpace.x3),
            ],
          ),
        ),
        SliverList.builder(
          itemCount: shown.length + 1,
          itemBuilder: (context, i) {
            if (i == shown.length) return _tail(s, shown, query);
            final chat = shown[i];
            final there = had.contains(chat.id);
            final row = widget.row(chat.id);
            return SelectionRow(
              key: ValueKey(chat.id),
              leading: Icon(row.icon),
              title: Text(chat.name),
              subtitle: there
                  ? Text(s.inLibrary)
                  : row.detail.isEmpty
                  ? null
                  : Text(row.detail),
              selected: there || _picked.contains(chat.id),
              enabled: !there,
              multi: true,
              onTap: _adding ? null : () => _toggle(chat.id),
            );
          },
        ),
      ],
    );

    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) _left = true;
      },
      child: Material(
        color: theme.colorScheme.surface,
        child: SafeArea(
          child: KDetailTitleHost(
            child: KPageFrame(
              maxWidth: KLayout.readable,
              header: PageHeader(
                title: title,
                onBack: () => Navigator.of(context).maybePop(),
                titleInContent: true,
                shellActions: false,
              ),
              child: Column(
                children: [
                  Expanded(child: list),
                  footer,
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Under the rows. Built when the end of the list is near, so it asks for
  /// the next page; not while the search hides rows, which would read every
  /// chat of the account.
  Widget _tail(TelegramStrings s, List<CloudFolder> shown, String query) {
    final error = _error;
    final filtering = query.isNotEmpty;
    if (error == null && !_loading && _more && !filtering) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _load());
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_readAny && shown.isEmpty && (filtering || !_more))
          Padding(
            padding: const EdgeInsets.symmetric(vertical: KSpace.x3),
            child: Text(filtering ? s.noChatMatches : s.noChats),
          ),
        if (_retryAt case final retryAt?)
          Padding(
            padding: const EdgeInsets.only(bottom: KSpace.x3),
            child: KInlineNotice(
              icon: KIcons.duration,
              title: s.limitedTitle,
              message: s.limitedBody,
              actionLabel: s.retry,
              onAction: _load,
              retryAt: retryAt,
              retryLabelOf: (left) => s.retryIn(waitText(left)),
              readyAnnouncement: s.retry,
              retryNow: widget.now,
            ),
          )
        else if (error != null && !_readAny)
          KEmpty(
            icon: KIcons.serverUnreachable,
            title: s.chatsFailed,
            announce: true,
            action: FilledButton.tonal(onPressed: _load, child: Text(s.retry)),
          )
        else if (error != null)
          Semantics(
            liveRegion: true,
            child: Wrap(
              alignment: WrapAlignment.center,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: KSpace.x2,
              children: [
                Text(s.moreFailed),
                TextButton(onPressed: _load, child: Text(s.retry)),
              ],
            ),
          )
        else if (_loading || (_more && !filtering))
          Padding(
            padding: const EdgeInsets.all(KSpace.x4),
            child: Center(
              child: Semantics(label: s.loadingChats, child: const KSpinner()),
            ),
          )
        else if (_more)
          Center(
            child: TextButton(onPressed: _load, child: Text(s.loadMore)),
          ),
      ],
    );
  }
}
