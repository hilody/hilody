import 'dart:math' as math;

import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';

/// The floating pill at the foot of the web page: ← → share 🧩 open outside.
/// A null callback dims its button. It goes in `bottomNavigationBar` with
/// `extendBody`: the page runs under it, a toast sits above it.
class WebPagePill extends StatelessWidget {
  const WebPagePill({
    super.key,
    required this.onBack,
    required this.onForward,
    required this.onShare,
    required this.openInApp,
    required this.onOpenBrowser,
  });

  static const double height = 52;
  static const double maxWidth = 332;
  static const double _padding = 9;

  /// Of every button: its target fills the height of the pill.
  static const buttonPadding = EdgeInsets.symmetric(
    horizontal: KSpace.x2,
    vertical: (height - KIconSize.md) / 2,
  );

  final VoidCallback? onBack;
  final VoidCallback? onForward;
  final VoidCallback? onShare;
  final Widget openInApp;
  final VoidCallback? onOpenBrowser;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final system = MediaQuery.viewPaddingOf(context).bottom;
    // Only the pill itself takes touches: beside it they reach the page.
    return Padding(
      padding: EdgeInsets.fromLTRB(
        KSpace.x4,
        0,
        KSpace.x4,
        math.max(KSpace.x2, system),
      ),
      child: Align(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: maxWidth),
          child: KFloatingBlock(
            borderRadius: KRadius.full,
            child: SizedBox(
              height: height,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: _padding),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    KIconButton(
                      icon: KIcons.back,
                      tooltip: l10n.pluginsWebBack,
                      padding: buttonPadding,
                      onPressed: onBack,
                    ),
                    KIconButton(
                      icon: KIcons.forward,
                      tooltip: l10n.pluginsWebForward,
                      padding: buttonPadding,
                      onPressed: onForward,
                    ),
                    KIconButton(
                      icon: KIcons.share,
                      tooltip: l10n.pluginsWebShare,
                      padding: buttonPadding,
                      onPressed: onShare,
                    ),
                    openInApp,
                    KIconButton(
                      icon: KIcons.openInNew,
                      tooltip: l10n.pluginsWebOpenBrowser,
                      padding: buttonPadding,
                      onPressed: onOpenBrowser,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
