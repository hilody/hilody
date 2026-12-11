import 'package:material_ui/material_ui.dart';

import '../../layout/form_factor.dart';
import '../../tokens/k_space.dart';
import 'k_folder_picker.dart';
import 'k_folder_picker_head.dart';
import 'k_folder_picker_list.dart';
import 'k_folder_picker_loader.dart';
import 'k_folder_picker_reveal.dart';
import 'k_folder_picker_source.dart';
import 'k_folder_picker_states.dart';

/// What [KFolderPickerBody] shows for the state of its loader: title, header,
/// banner, list (with the spinner over it) and footer. From 150 % text the
/// title, header and banner scroll with the list.
class KFolderPickerView extends StatelessWidget {
  const KFolderPickerView({
    super.key,
    required this.config,
    required this.loader,
    required this.reveal,
    required this.scroll,
    required this.headFocus,
    required this.onOpen,
    required this.onUp,
  });

  final KFolderPickerBody config;
  final KFolderPickerLoader loader;
  final KFolderPickerReveal reveal;
  final ScrollController scroll;
  final FocusNode headFocus;

  /// Opens the level with this id (null = top).
  final ValueChanged<String?> onOpen;
  final VoidCallback onUp;

  @override
  Widget build(BuildContext context) {
    final texts = config.texts;
    final level = loader.level;
    final large = MediaQuery.textScalerOf(context).scale(1) >= 1.5;
    final top = <Widget>[
      KFolderPickerTitle(texts: texts),
      if (level != null)
        KFolderPickerHead(
          level: level,
          texts: texts,
          focusNode: headFocus,
          onOpen: (id) => id == level.parentId ? onUp() : onOpen(id),
        ),
      // A rounded notice never touches the sheet's edges.
      if (config.banner != null)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: KSpace.x4),
          child: config.banner,
        ),
    ];
    final list = CustomScrollView(
      controller: scroll,
      // The picker is as tall as its level and scrolls only past the maximum
      // the sheet gives it.
      shrinkWrap: true,
      slivers: [
        if (large) SliverToBoxAdapter(child: Column(children: top)),
        ...kFolderPickerSlivers(
          texts: texts,
          loader: loader,
          reveal: reveal,
          level: level,
          notice: config.notice,
          listEnd: config.listEnd,
          onOpen: onOpen,
        ),
      ],
    );
    // No level yet, or the spinner over the old rows: give the sentence the
    // room it needs, so it is not squeezed into a short list.
    final needsRoom =
        loader.showSpinner ||
        (level == null && config.notice == null && !loader.failed);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (!large) ...top,
        Flexible(
          child: Stack(
            children: [
              ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: needsRoom ? _loadingRoom : 0,
                ),
                child: list,
              ),
              if (loader.showSpinner)
                Positioned.fill(
                  child: Center(
                    child: KFolderPickerLoading(message: texts.loading),
                  ),
                ),
            ],
          ),
        ),
        _footer(context, level),
      ],
    );
  }

  /// Height of [KFolderPickerLoading]: its padding, spinner, gap and line.
  static const double _loadingRoom = KSpace.x6 * 4 + KSpace.x3 + 20;

  Widget _footer(BuildContext context, KFolderLevel? level) {
    final ready =
        level != null &&
        config.notice == null &&
        !loader.loading &&
        !loader.failed &&
        config.primaryEnabled(level);
    final path = level?.fullPath;
    final wide = FormFactor.of(context) == FormFactor.desktop;
    return KFolderPickerFooter(
      dismiss: config.texts.dismiss,
      primaryLabel: level == null ? '' : config.primaryLabel(level),
      onPrimary: ready ? () => config.onChosen(level) : null,
      onDismiss: config.onDismiss,
      note:
          config.footerNote ??
          (wide && path != null
              ? Text(path, maxLines: 2, overflow: TextOverflow.ellipsis)
              : null),
    );
  }
}
