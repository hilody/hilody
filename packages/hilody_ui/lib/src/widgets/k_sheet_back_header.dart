import 'package:material_ui/material_ui.dart';

import '../icons/k_icons.dart';
import '../layout/form_factor.dart';
import '../tokens/k_icon_size.dart';
import '../tokens/k_layout.dart';
import '../tokens/k_shape.dart';
import '../tokens/k_space.dart';
import 'k_busy_modal_scope.dart';
import 'k_focus_ink_well.dart';
import 'k_gap.dart';
import 'k_modal_title.dart';
import 'picker_frame.dart';

/// One back target for a modal sub-page. Trailing controls stay independent.
class KSheetBackHeader extends StatelessWidget {
  const KSheetBackHeader({
    super.key,
    required this.title,
    required this.onBack,
    this.backTooltip,
    this.actions = const [],
    this.hasDraft = false,
    this.compact = false,
  });

  final String title;
  final VoidCallback onBack;
  final String? backTooltip;
  final List<Widget> actions;
  final bool hasDraft;

  /// The header of a submenu beside its menu: the small title on desktop, and
  /// the back button is its only button.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final busy = KBusyModalScope.of(context);
    final desktop = FormFactor.of(context) == FormFactor.desktop;
    final text = Theme.of(context).textTheme;
    final back =
        backTooltip ?? MaterialLocalizations.of(context).backButtonTooltip;
    return Padding(
      padding: desktop
          ? const EdgeInsets.symmetric(horizontal: KSpace.x2)
          : const EdgeInsetsDirectional.fromSTEB(
              KSpace.x3,
              0,
              KSpace.x4,
              KSpace.x2,
            ),
      child: Row(
        children: [
          Expanded(
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: Semantics(
                container: true,
                excludeSemantics: true,
                button: true,
                enabled: !busy,
                label: '$title, $back',
                onTap: busy ? null : onBack,
                child: Opacity(
                  opacity: busy ? .5 : 1,
                  child: KFocusInkWell(
                    borderRadius: KRadius.full,
                    onTap: busy ? null : onBack,
                    child: Container(
                      height: desktop
                          ? KLayout.minTargetDesktop
                          : KLayout.minTarget,
                      padding: const EdgeInsetsDirectional.only(
                        start: KSpace.x3,
                        end: KSpace.x4,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(KIcons.back, size: KIconSize.md),
                          const KGap(KSpace.x2),
                          Flexible(
                            child: Text(
                              title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: pickerTitleStyle(
                                text,
                                compact: compact && desktop,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          ...actions,
          if ((desktop && !compact) || hasDraft)
            kModalCloseButton(context, onClose: onBack),
        ],
      ),
    );
  }
}
