import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kanaru_ui/kanaru_ui.dart';

import '../../../l10n/gen/app_localizations.dart';
import '../../library/state/home/home_refresh.dart';
import '../../library/state/scan/scan_startup.dart';
import '../../library/ui/browse/library_list_scaffold.dart';
import '../../library/ui/selection/selection_inset.dart';
import '../home/ui/home_body.dart';
import '../home/ui/home_status_slot.dart';

/// Home: the status card (missing permission or the scan) and the five
/// shelves, over the full width like the library lists; the header stays put.
///
/// After its first frame it asks the scanner for its startup work (the
/// incremental scan and the garbage collection). The trigger lives here
/// because Home is the first page after setup; a feature that opens another
/// page first (restoring the last tab, a deep link) must call
/// `scanStartupWorkProvider` too. It also checks whether the day changed, on
/// mount and every time the app comes back to the front, so "a year ago"
/// moves on without a timer.
class HomePage extends ConsumerStatefulWidget {
  const HomePage({super.key});

  @override
  ConsumerState<HomePage> createState() => _HomePageState();
}

class _HomePageState extends ConsumerState<HomePage> {
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _checkDay);
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(scanStartupWorkProvider)();
      _checkDay();
    });
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  void _checkDay() {
    if (mounted) ref.read(homeRefreshProvider.notifier).checkDay();
  }

  @override
  Widget build(BuildContext context) {
    final gutter = libraryGutter(context);
    final l10n = AppLocalizations.of(context);
    return Column(
      children: [
        Padding(
          padding: EdgeInsets.symmetric(horizontal: gutter),
          child: PageHeader(title: l10n.navHome),
        ),
        Expanded(
          child: CustomScrollView(
            slivers: [
              // One box for the card and the shelves: a card that hides itself
              // leaves a zero-height sliver, which the framework treats as not
              // visible (its widgets drop out of semantics and finders).
              SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: EdgeInsets.symmetric(horizontal: gutter),
                      child: const HomeStatusSlot(),
                    ),
                    const HomeBody(),
                  ],
                ),
              ),
              const SelectionInsetSliver(),
            ],
          ),
        ),
      ],
    );
  }
}
