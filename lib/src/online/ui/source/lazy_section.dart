import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/ui/browse/library_list_scaffold.dart';
import '../../domain/contract/online_card.dart';
import '../../domain/contract/online_page.dart';
import '../../state/browse/tab_state.dart';
import '../rows/online_section.dart';
import '../states/online_icons.dart';
import 'cache_probe.dart';
import 'lazy_skeleton.dart';

/// A section whose cards load on their own. It asks for them from layout:
/// while any part of it is inside the cache extent it calls [onNeeded] (once
/// per entry), and when it leaves it [onGone] (a waiting request is
/// dropped). Both are called after the frame, never during layout.
///
/// Shows its title with skeleton rows (list) or one skeleton shelf while it
/// waits or loads, a compact notice with [Thử lại] when it failed, and the
/// normal section once loaded. An empty answer draws nothing.
class LazySection extends StatelessWidget {
  const LazySection({
    super.key,
    required this.section,
    required this.state,
    required this.onNeeded,
    required this.onGone,
    required this.onRetry,
    required this.loaded,
  });

  final PageSection section;

  /// Null until the page asked for it.
  final LazyState? state;
  final VoidCallback onNeeded;
  final VoidCallback onGone;
  final VoidCallback onRetry;

  /// Slivers of the section once its cards are there.
  final List<Widget> Function(List<OnlineCard> cards) loaded;

  @override
  Widget build(BuildContext context) {
    final state = this.state;
    final Widget child;
    if (state is LazyLoaded) {
      child = state.cards.isEmpty
          ? const SliverToBoxAdapter()
          : SliverMainAxisGroup(slivers: loaded(state.cards));
    } else if (state is LazyFailed) {
      child = SliverToBoxAdapter(
        child: _Failed(title: section.title, onRetry: onRetry),
      );
    } else {
      child = SliverMainAxisGroup(
        slivers: [
          if (section.title != null)
            sectionTitleSliver(section.title!, libraryGutter(context)),
          SliverToBoxAdapter(
            child: LazySkeleton(list: section.layout != SectionLayout.shelf),
          ),
        ],
      );
    }
    // A section put back to "not asked" gets a fresh probe, which reports
    // being in the cache again, so the page asks for it a second time.
    return CacheProbe(
      key: ValueKey(state == null),
      onChanged: (inCache) => inCache ? onNeeded() : onGone(),
      child: child,
    );
  }
}

class _Failed extends StatelessWidget {
  const _Failed({required this.title, required this.onRetry});

  final String? title;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: libraryGutter(context),
        vertical: KSpace.x2,
      ),
      child: KInlineNotice(
        tone: KInlineNoticeTone.error,
        icon: onlineErrorIcon,
        message: title == null
            ? l10n.onlineSectionFailedUntitled
            : l10n.onlineSectionFailedTitle(title!),
        actionLabel: l10n.onlineRetry,
        onAction: onRetry,
      ),
    );
  }
}
