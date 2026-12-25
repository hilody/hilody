import 'dart:async';

import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

/// Width of the equalizer's desktop dialogs.
const double equalizerDialogWidth = 640;

/// The top row of an equalizer page on the phone: ← title, then [actions].
class EqualizerPhoneHeader extends StatelessWidget {
  const EqualizerPhoneHeader({
    super.key,
    required this.title,
    this.actions = const [],
  });

  final String title;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => Padding(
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
          tooltip: MaterialLocalizations.of(context).backButtonTooltip,
          onPressed: () => unawaited(Navigator.of(context).maybePop()),
        ),
        Expanded(
          child: Semantics(
            container: true,
            header: true,
            child: Text(
              title,
              textScaler: pageTitleScaler(context),
              style: Theme.of(context).textTheme.titleLarge
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
          ),
        ),
        ...actions,
      ],
    ),
  );
}
