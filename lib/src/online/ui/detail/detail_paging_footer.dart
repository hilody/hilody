import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../state/detail/detail_state.dart';
import '../../state/search/online_search_state.dart' show SearchResults;
import '../search/paging_footer.dart';
import '../source/cache_probe.dart';

/// Below the last row of an album, playlist or artist page: "Đang tải thêm…"
/// while more pages can come, the failure of a page as a compact band (rows kept)
/// when one failed, nothing at the end (these pages draw no "end of list"
/// line). It is the search page's footer: the page's paging state is handed
/// over in that footer's terms (it reads only the paging state, the next
/// token and the install).
///
/// It is also the paging trigger: a [CacheProbe] says when the footer is
/// inside the list's cache extent, which means the end of the rows is near,
/// on either shell and whatever else scrolls beside the list. [onNearEnd]
/// runs once per `next` token while it is near. This is a sliver.
class DetailPagingFooter extends StatefulWidget {
  const DetailPagingFooter({
    super.key,
    required this.loaded,
    required this.installId,
    required this.sourceName,
    required this.onNearEnd,
    required this.onRetry,
  });

  final DetailLoaded loaded;
  final String installId;
  final String sourceName;

  /// Asks for the next page; the owner ignores it while one loads or failed.
  final VoidCallback onNearEnd;
  final VoidCallback onRetry;

  @override
  State<DetailPagingFooter> createState() => _DetailPagingFooterState();
}

class _DetailPagingFooterState extends State<DetailPagingFooter> {
  bool _near = false;
  String? _asked;

  @override
  void didUpdateWidget(DetailPagingFooter old) {
    super.didUpdateWidget(old);
    // A page landed and the footer is still near: the next one is due.
    if (_near) _ask(afterFrame: true);
  }

  void _onNear(bool near) {
    _near = near;
    if (near) _ask(afterFrame: false);
  }

  /// [afterFrame]: called while building, so the request waits for the frame
  /// (the probe's own callback already runs after one).
  void _ask({required bool afterFrame}) {
    final next = widget.loaded.next;
    if (next == null || next == _asked) return;
    _asked = next;
    if (!afterFrame) return widget.onNearEnd();
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onNearEnd();
    });
  }

  @override
  Widget build(BuildContext context) => CacheProbe(
    onChanged: _onNear,
    child: SliverToBoxAdapter(
      child: PagingFooter(
        results: SearchResults(
          sections: const [],
          next: widget.loaded.next,
          rowsLoaded: widget.loaded.rows.length,
          paging: widget.loaded.paging,
        ),
        searchKey: (installId: widget.installId, query: ''),
        sourceName: widget.sourceName,
        onRetry: widget.onRetry,
        failedMessage: AppLocalizations.of(context).onlineNextPageFailed,
      ),
    ),
  );
}
