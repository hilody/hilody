import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../../layout/form_factor.dart';
import '../picker_footer.dart';
import 'k_folder_picker_head.dart';
import 'k_folder_picker_loader.dart';
import 'k_folder_picker_reveal.dart';
import 'k_folder_picker_rows.dart';
import 'k_folder_picker_source.dart';

/// Step-by-step folder picker: title, caption, header of the open level, one
/// level of sub-folders, footer with [onDismiss] and a primary button. It
/// knows no data source (see [KFolderPickerSource]) and holds no l10n, so it
/// sits in a page or in the sheet of [showKFolderPicker]; it needs a bounded
/// height. Back goes one level up, and closes at the top.
///
/// [primaryLabel] gets the full name; cut a folder name in it with
/// [kFolderPickerLabelName]. The primary button is off while loading, after a
/// failed load and while a [notice] stands in for the rows. [banner] sits
/// above the rows, [listEnd] after them, [footerNote] beside the buttons
/// (default on wide windows: the full path). [reload] asks again for the
/// current level (or [openAt] when given).
class KFolderPickerBody extends StatefulWidget {
  const KFolderPickerBody({
    super.key,
    required this.source,
    required this.texts,
    required this.primaryLabel,
    required this.primaryEnabled,
    required this.onChosen,
    required this.onDismiss,
    this.openAt,
    this.banner,
    this.footerNote,
    this.notice,
    this.listEnd,
    this.reload,
  });

  final KFolderPickerSource source;
  final KFolderPickerTexts texts;
  final String Function(KFolderLevel level) primaryLabel;
  final bool Function(KFolderLevel level) primaryEnabled;
  final ValueChanged<KFolderLevel> onChosen;
  final VoidCallback onDismiss;
  final String? openAt;
  final Widget? banner;
  final Widget? footerNote;
  final Widget? notice;
  final Widget? listEnd;
  final Listenable? reload;

  @override
  State<KFolderPickerBody> createState() => _KFolderPickerBodyState();
}

class _KFolderPickerBodyState extends State<KFolderPickerBody>
    with SingleTickerProviderStateMixin {
  late final KFolderPickerLoader _loader = KFolderPickerLoader(widget.source);
  late final KFolderPickerReveal _reveal = KFolderPickerReveal(vsync: this);
  final _scroll = ScrollController();
  final _headFocus = FocusNode(debugLabel: 'KFolderPickerHead');
  String? _leaving;

  @override
  void initState() {
    super.initState();
    _loader.onArrive = _arrived;
    _loader.load(widget.openAt);
    _loader.addListener(_changed);
    widget.reload?.addListener(_reload);
  }

  @override
  void didUpdateWidget(KFolderPickerBody old) {
    super.didUpdateWidget(old);
    if (old.reload != widget.reload) {
      old.reload?.removeListener(_reload);
      widget.reload?.addListener(_reload);
    }
  }

  @override
  void dispose() {
    widget.reload?.removeListener(_reload);
    _loader.dispose();
    _reveal.dispose();
    _scroll.dispose();
    _headFocus.dispose();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  void _reload() => _loader.load(widget.openAt ?? _loader.level?.id);

  void _open(String? id) {
    _reveal.stop();
    _loader.load(id);
  }

  void _up() {
    final level = _loader.level;
    if (level == null || level.parentId == null) return;
    _leaving = level.id;
    _loader.load(level.parentId);
  }

  /// A new level came: top of the list, focus on the header, and after a move
  /// up the folder just left is tinted and scrolled into view.
  void _arrived(KFolderLevel? previous, KFolderLevel next) {
    final leaving = _leaving;
    _leaving = null;
    if (previous == null || previous.id == next.id) return;
    if (_scroll.hasClients) _scroll.jumpTo(0);
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (mounted && _headFocus.context != null) _headFocus.requestFocus();
    });
    final at = leaving == null
        ? -1
        : next.entries.indexWhere((e) => e.id == leaving);
    if (at >= 0) {
      _reveal.start(
        id: leaving!,
        index: at,
        reduceMotion: MediaQuery.disableAnimationsOf(context),
        scroll: _scroll,
        mounted: () => mounted,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final texts = widget.texts;
    final level = _loader.level;
    final large = MediaQuery.textScalerOf(context).scale(1) >= 1.5;
    final top = <Widget>[
      KFolderPickerTitle(texts: texts),
      if (level != null)
        KFolderPickerHead(
          level: level,
          texts: texts,
          focusNode: _headFocus,
          onOpen: (id) => id == level.parentId ? _up() : _open(id),
        ),
      ?widget.banner,
    ];
    final scroll = CustomScrollView(
      controller: _scroll,
      slivers: [
        if (large) SliverToBoxAdapter(child: Column(children: top)),
        ..._slivers(level),
      ],
    );
    final body = Column(
      children: [
        if (!large) ...top,
        Expanded(
          child: Stack(
            children: [
              Positioned.fill(child: scroll),
              if (_loader.showSpinner)
                Positioned.fill(
                  child: Center(
                    child: KFolderPickerLoading(message: texts.loading),
                  ),
                ),
            ],
          ),
        ),
        _footer(level),
      ],
    );
    return PopScope(
      canPop: level?.parentId == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _up();
      },
      child: body,
    );
  }

  List<Widget> _slivers(KFolderLevel? level) {
    final texts = widget.texts;
    if (widget.notice != null) {
      return [SliverFillRemaining(hasScrollBody: false, child: widget.notice)];
    }
    if (_loader.failed) {
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: Center(
            child: KFolderPickerFailed(
              texts: texts,
              onRetry: () => _loader.load(_loader.target),
            ),
          ),
        ),
      ];
    }
    if (level == null) return const [];
    final entries = level.entries;
    final rows = entries.isEmpty
        ? SliverToBoxAdapter(child: KFolderPickerEmpty(message: texts.empty))
        : SliverList.builder(
            itemCount: entries.length,
            itemBuilder: (context, i) {
              final entry = entries[i];
              final flashed = entry.id == _reveal.id;
              return KFolderPickerRow(
                key: flashed ? GlobalObjectKey(entry.id) : ValueKey(entry.id),
                entry: entry,
                flash: flashed ? _reveal.strength : null,
                onTap: () => _open(entry.id),
              );
            },
          );
    final end = widget.listEnd;
    final group = SliverMainAxisGroup(
      slivers: [
        rows,
        if (end != null) SliverToBoxAdapter(child: end),
      ],
    );
    if (!_loader.loading) return [group];
    return [
      SliverOpacity(opacity: 0.5, sliver: SliverIgnorePointer(sliver: group)),
    ];
  }

  Widget _footer(KFolderLevel? level) {
    final texts = widget.texts;
    final ready =
        level != null &&
        widget.notice == null &&
        !_loader.loading &&
        !_loader.failed &&
        widget.primaryEnabled(level);
    final path = level?.fullPath;
    final wide = FormFactor.of(context) == FormFactor.desktop;
    return PickerFooter(
      primaryFirstWhenStacked: true,
      note:
          widget.footerNote ??
          (wide && path != null
              ? Text(path, maxLines: 2, overflow: TextOverflow.ellipsis)
              : null),
      buttons: [
        TextButton(onPressed: widget.onDismiss, child: Text(texts.dismiss)),
        FilledButton(
          onPressed: ready ? () => widget.onChosen(level) : null,
          child: Text(level == null ? '' : widget.primaryLabel(level)),
        ),
      ],
    );
  }
}
