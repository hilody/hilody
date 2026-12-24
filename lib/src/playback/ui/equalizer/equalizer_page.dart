import 'dart:async';

import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import 'equalizer_body.dart';
import 'equalizer_header.dart';

/// Width of the desktop dialog.
const double _dialogWidth = 640;

/// Opens the equalizer over whatever asked for it: a full page on the phone
/// shell, a dialog on desktop. Closing it goes back there.
Future<void> showEqualizer(BuildContext context) {
  if (FormFactor.of(context) == FormFactor.desktop) {
    return showKOverlayPage<void>(
      context,
      title: AppLocalizations.of(context).playbackEqTitle,
      maxWidth: _dialogWidth,
      actions: const [
        EqualizerMenuButton(),
        KGap(KSpace.x2),
        EqualizerSwitch(),
        KGap(KSpace.x2),
      ],
      builder: (_) =>
          const SingleChildScrollView(child: EqualizerBody(desktop: true)),
    );
  }
  final navigator = Navigator.of(context, rootNavigator: true);
  final themes = InheritedTheme.capture(from: context, to: navigator.context);
  return navigator.push<void>(
    MaterialPageRoute<void>(builder: (_) => themes.wrap(const EqualizerPage())),
  );
}

/// The phone page: ← title ⋮ switch, then the body.
class EqualizerPage extends StatelessWidget {
  const EqualizerPage({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    void close() => unawaited(Navigator.of(context).maybePop());
    return KModalEscScope(
      onDismiss: close,
      // Its own messenger, so an undo bar leaves with the page.
      child: ScaffoldMessenger(
        child: Scaffold(
          body: SafeArea(
            bottom: false,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    KSpace.x1,
                    KSpace.x2,
                    KSpace.x4,
                    KSpace.x2,
                  ),
                  child: Row(
                    spacing: KSpace.x1,
                    children: [
                      KIconButton(
                        icon: KIcons.back,
                        padding: const EdgeInsets.all(KSpace.x3),
                        tooltip: MaterialLocalizations.of(context)
                            .backButtonTooltip,
                        onPressed: close,
                      ),
                      Expanded(
                        child: Semantics(
                          container: true,
                          header: true,
                          child: Text(
                            AppLocalizations.of(context).playbackEqTitle,
                            style: theme.textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                      const EqualizerMenuButton(),
                      const KGap(KSpace.x1),
                      const EqualizerSwitch(),
                    ],
                  ),
                ),
                Expanded(
                  child: SingleChildScrollView(
                    padding: EdgeInsets.only(
                      bottom: MediaQuery.viewPaddingOf(context).bottom,
                    ),
                    child: const EqualizerBody(desktop: false),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
