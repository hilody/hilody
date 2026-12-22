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
import 'k_folder_picker_toast_host.dart';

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
    // No level yet, or the spinner over the old rows: the list area keeps the
    // height it had (or, with nothing to keep, the height of the loading
    // line), so the sheet does not jump while a level loads.
    final needsRoom =
        loader.showSpinner ||
        (level == null && config.notice == null && !loader.failed);
    return Column(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Flexible(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!large) ...top,
              Flexible(
                child: _ListArea(
                  hold: loader.showSpinner,
                  loading: needsRoom
                      ? KFolderPickerLoading(message: texts.loading)
                      : null,
                  showLoading: loader.showSpinner,
                  child: list,
                ),
              ),
            ],
          ),
        ),
        _footer(context, level),
      ],
    );
  }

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

/// The list with the loading line over it. While [hold] it is at least as tall
/// as it was before; with nothing held, [loading] (when given) sits in the
/// area and sets its minimum height, measured at the current text scale.
class _ListArea extends StatefulWidget {
  const _ListArea({
    required this.hold,
    required this.loading,
    required this.showLoading,
    required this.child,
  });

  final bool hold;
  final Widget? loading;
  final bool showLoading;
  final Widget child;

  @override
  State<_ListArea> createState() => _ListAreaState();
}

class _ListAreaState extends State<_ListArea> {
  double _height = 0;

  @override
  Widget build(BuildContext context) {
    final loading = widget.loading;
    return Stack(
      alignment: _height == 0 ? Alignment.center : Alignment.topCenter,
      children: [
        ConstrainedBox(
          constraints: BoxConstraints(minHeight: widget.hold ? _height : 0),
          child: KFolderPickerMeasureHeight(
            // Only a settled list is kept; while loading it is held.
            onHeight: (value) {
              if (widget.loading == null) _height = value;
            },
            child: widget.child,
          ),
        ),
        if (loading != null && _height == 0)
          // Nothing to keep: the line itself takes its room (measured at the
          // current text scale); it is only shown once the spinner is due.
          ExcludeSemantics(
            excluding: !widget.showLoading,
            child: Opacity(
              opacity: widget.showLoading ? 1 : 0,
              child: TickerMode(enabled: widget.showLoading, child: loading),
            ),
          )
        else if (loading != null && widget.showLoading)
          // Over a level shorter than the line, it shrinks instead of
          // growing the area: the height stays what it was.
          Positioned.fill(
            child: FittedBox(fit: BoxFit.scaleDown, child: loading),
          ),
      ],
    );
  }
}
