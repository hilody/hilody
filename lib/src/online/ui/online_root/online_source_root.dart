import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../domain/source/source_list.dart';
import '../../state/source/online_sources_provider.dart';
import '../sheet/online_sources_sheet.dart';
import 'no_source_page.dart';
import 'online_root_header.dart';
import 'online_search_root.dart';

final _log = Logger('online');

/// The Trực tuyến root: the header of the current source (🔍 and its icon)
/// over that source's body. Loading and a failed read show the bare frame;
/// no streaming plugin shows [NoSourcePage].
class OnlineSourceRoot extends ConsumerStatefulWidget {
  const OnlineSourceRoot({super.key});

  @override
  ConsumerState<OnlineSourceRoot> createState() => _OnlineSourceRootState();
}

class _OnlineSourceRootState extends ConsumerState<OnlineSourceRoot> {
  // Owned here, outside the body that is re-keyed per source, so it survives
  // a switch of source.
  final _sourcesFocus = FocusNode(debugLabel: 'online sources button');

  @override
  void dispose() {
    _sourcesFocus.dispose();
    super.dispose();
  }

  /// Takes focus back only when the sheet just closed: after it sent the user
  /// to another page, that page keeps the focus.
  Future<void> _openSheet() async {
    final result = await showOnlineSourcesSheet(context);
    if (mounted && result == SourcesSheetResult.closed) {
      _sourcesFocus.requestFocus();
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(onlineSourcesProvider, (_, next) {
      if (next.hasError) {
        _log.warning('Reading the sources failed: ${next.error.runtimeType}');
      }
    });
    final view = ref.watch(onlineSourcesProvider).value;
    final title = AppLocalizations.of(context).onlineTitle;
    if (view == null) {
      return OnlineRootFrame(
        title: title,
        actions: const [],
        child: const SizedBox.shrink(),
      );
    }
    if (view.rows.isEmpty) {
      return NoSourcePage(onSources: _openSheet, focusNode: _sourcesFocus);
    }
    final current = view.rows
        .where((r) => r.installId == view.currentId)
        .firstOrNull;
    if (current == null) {
      // Sources exist but none is usable now (all locked): the sheet is the
      // way out.
      return OnlineRootFrame(
        title: title,
        actions: [
          OnlineSourcesButton(onPressed: _openSheet, focusNode: _sourcesFocus),
        ],
        child: const SizedBox.shrink(),
      );
    }
    return _currentSource(current);
  }

  Widget _currentSource(SourceRowData current) => OnlineRootFrame(
    title: current.name,
    actions: [
      OnlineSearchButton(
        installId: current.installId,
        sourceName: current.name,
      ),
      OnlineSourcesButton(
        installId: current.installId,
        sourceName: current.name,
        onPressed: _openSheet,
        focusNode: _sourcesFocus,
      ),
    ],
    // A new key scrolls the body back to the top on a switch.
    child: KeyedSubtree(
      key: ValueKey(current.installId),
      child: OnlineSearchRoot(installId: current.installId),
    ),
  );
}
