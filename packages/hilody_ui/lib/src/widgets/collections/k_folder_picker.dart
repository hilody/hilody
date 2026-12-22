import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import 'k_folder_picker_loader.dart';
import 'k_folder_picker_pointer.dart';
import 'k_folder_picker_reveal.dart';
import 'k_folder_picker_source.dart';
import 'k_folder_picker_view.dart';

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
/// current level (the failed target after a failed load).
///
/// [openAt] is where the picker starts, and moves it there again whenever it
/// changes to another id; a reload never goes back to it. A new [source]
/// replaces the old one at once and the picker asks it for the same level.
/// [tapOutsideCloses] is for a body in a sheet or dialog: a tap on the scrim
/// calls [onDismiss] instead of going one level up like Back.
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
    this.tapOutsideCloses = false,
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
  final bool tapOutsideCloses;

  @override
  State<KFolderPickerBody> createState() => _KFolderPickerBodyState();
}

class _KFolderPickerBodyState extends State<KFolderPickerBody>
    with SingleTickerProviderStateMixin {
  late KFolderPickerLoader _loader = _newLoader();
  late final KFolderPickerReveal _reveal = KFolderPickerReveal(vsync: this);
  final _pointer = KFolderPickerPointerWatch();
  final _scroll = ScrollController();
  final _headFocus = FocusNode(debugLabel: 'KFolderPickerHead');
  String? _leaving;

  KFolderPickerLoader _newLoader() =>
      KFolderPickerLoader(widget.source)..onArrive = _arrived;

  @override
  void initState() {
    super.initState();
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
    if (old.source != widget.source) {
      final at = _current;
      _loader.dispose();
      _reveal.stop();
      _leaving = null;
      _loader = _newLoader();
      _loadQuietly(at);
    } else if (widget.openAt != null && widget.openAt != old.openAt) {
      _loadQuietly(widget.openAt);
    }
  }

  @override
  void dispose() {
    widget.reload?.removeListener(_reload);
    _loader.dispose();
    _reveal.dispose();
    _pointer.dispose();
    _scroll.dispose();
    _headFocus.dispose();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  /// The level a reload asks for: what a failed load was after, else the
  /// level on screen.
  String? get _current => _loader.failed || _loader.level == null
      ? _loader.target
      : _loader.level!.id;

  void _reload() => _loader.load(_current);

  /// Loads while the widget is being updated: the build that follows reads the
  /// state, so listeners must not ask for another one.
  void _loadQuietly(String? id) {
    _loader.removeListener(_changed);
    _loader.load(id);
    _loader.addListener(_changed);
  }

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

  /// Focus goes to the header of the new level; at the top level the header
  /// is not focusable, so the first focusable thing of the picker takes it.
  void _focusHeader() {
    if (!mounted) return;
    if (_headFocus.context != null && _headFocus.canRequestFocus) {
      _headFocus.requestFocus();
    } else {
      FocusScope.of(context).nextFocus();
    }
  }

  /// A new level came: top of the list, focus on the header, and after a move
  /// up the folder just left is tinted and scrolled into view.
  void _arrived(KFolderLevel? previous, KFolderLevel next) {
    final leaving = _leaving;
    _leaving = null;
    if (previous == null || previous.id == next.id) return;
    // A row still being looked for belonged to the level that left.
    _reveal.stop();
    if (_scroll.hasClients) _scroll.jumpTo(0);
    SchedulerBinding.instance.addPostFrameCallback((_) => _focusHeader());
    final at = leaving == null
        ? -1
        : next.entries.indexWhere((e) => e.id == leaving);
    if (at >= 0) {
      _reveal.start(
        id: leaving!,
        index: at,
        count: next.entries.length,
        reduceMotion: MediaQuery.disableAnimationsOf(context),
        scroll: _scroll,
        mounted: () => mounted,
      );
    }
  }

  /// Back goes one level up; a tap on the scrim (a pointer press) closes.
  void _popInvoked(bool didPop, Object? _) {
    if (didPop) return;
    if (widget.tapOutsideCloses && _pointer.active) {
      widget.onDismiss();
    } else {
      _up();
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: _loader.level?.parentId == null,
    onPopInvokedWithResult: _popInvoked,
    child: KFolderPickerView(
      config: widget,
      loader: _loader,
      reveal: _reveal,
      scroll: _scroll,
      headFocus: _headFocus,
      onOpen: _open,
      onUp: _up,
    ),
  );
}
