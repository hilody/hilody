import 'dart:async';

import 'package:hilody_ui/hilody_ui.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../foundation/domain/stored_data.dart';
import '../../../../foundation/format/size_text.dart';

/// A category of stored data with its size and, unless [StoredDataRow.readOnly],
/// a trash button that asks first.
class StoredDataRow extends StatefulWidget {
  const StoredDataRow({
    super.key,
    required this.data,
    required this.title,
    required this.description,
    required this.confirmTitle,
    required this.confirmMessage,
    this.clearLabel,
    this.leading,
    this.locked = false,
    this.destructive = false,
    this.sizeInMessage = false,
    this.warning,
    this.revision = 0,
    this.onMeasured,
    this.onCleared,
    this.keptDescription,
  }) : readOnly = false,
       shown = null;

  /// A size that is only shown, without a button.
  const StoredDataRow.readOnly({
    super.key,
    required this.data,
    required this.title,
    required this.description,
    this.leading,
    this.revision = 0,
    this.onMeasured,
    this.shown,
  }) : readOnly = true,
       confirmTitle = '',
       confirmMessage = '',
       clearLabel = null,
       locked = false,
       destructive = false,
       sizeInMessage = false,
       warning = null,
       keptDescription = null,
       onCleared = null;

  final StoredData data;

  /// Also the trash button's name when there is no [clearLabel]: then word it
  /// as the action ("Clear the cache").
  final String title;

  /// Says why when [locked].
  final String description;

  /// Instead of [description] while something is left after a clear: for data
  /// that keeps what is in use.
  final String? keptDescription;
  final String confirmTitle;
  final String confirmMessage;

  /// The trash button's name: the action and its object.
  final String? clearLabel;
  final IconData? leading;

  /// The trash is off, also when this turns on while the question is open.
  final bool locked;

  /// The confirm button is the destructive one.
  final bool destructive;

  /// The question starts with the size measured.
  final bool sizeInMessage;

  /// What is wrong, shown in the error colour in place of [description].
  final String? warning;

  /// What to show for the measured size when that is not the size itself:
  /// pending until it can be worked out, null bytes when it never can.
  final ({bool pending, int? bytes}) Function(int measured)? shown;

  /// A new value measures again (another row's clear changed this size).
  final int revision;

  /// Each finished measurement; null when the size cannot be read.
  final ValueChanged<int?>? onMeasured;

  /// A clear ended, whether or not it removed everything.
  final VoidCallback? onCleared;
  final bool readOnly;

  @override
  State<StoredDataRow> createState() => _StoredDataRowState();
}

class _StoredDataRowState extends State<StoredDataRow> {
  late Future<int?> _size = _measure();
  bool _busy = false;
  bool _cleared = false;
  bool _failed = false;

  @override
  void didUpdateWidget(StoredDataRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.data != oldWidget.data) {
      _size = _measure();
      _cleared = _failed = _busy = false;
    } else if (widget.revision != oldWidget.revision ||
        (oldWidget.locked && !widget.locked)) {
      // What held the lock may have written more.
      _size = _measure();
    }
  }

  Future<int?> _measure() {
    final data = widget.data;
    final size = _read(data);
    // then() never runs during the build that started the measurement.
    unawaited(
      size.then((bytes) {
        // A newer measurement replaces this one.
        if (mounted && widget.data == data && identical(size, _size)) {
          widget.onMeasured?.call(bytes);
        }
      }),
    );
    return size;
  }

  Future<int?> _read(StoredData data) async {
    try {
      return await data.sizeBytes();
    } on Object catch (error, stack) {
      Logger('settings.storage').warning('Measure ${data.id}', error, stack);
      return null;
    }
  }

  Future<void> _clear(int? bytes) async {
    final data = widget.data;
    final l = AppLocalizations.of(context);
    final confirmed = await confirmAction(
      context,
      title: widget.confirmTitle,
      message: widget.sizeInMessage && bytes != null
          ? '${formatBytes(bytes, l.localeName)}. ${widget.confirmMessage}'
          : widget.confirmMessage,
      confirmLabel: l.settingsDataClear,
      destructive: widget.destructive,
    );
    if (!confirmed || !mounted || widget.data != data || widget.locked) return;
    setState(() => _busy = true);
    var failed = false;
    try {
      await data.clear();
    } on Object catch (error, stack) {
      failed = true;
      Logger('settings.storage').warning('Clear ${data.id}', error, stack);
    }
    if (!mounted || widget.data != data) return;
    setState(() {
      _busy = false;
      _failed = failed;
      _cleared = !failed;
      _size = _measure();
    });
    widget.onCleared?.call();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final leading = widget.leading;
    return FutureBuilder<int?>(
      future: _size,
      builder: (context, snapshot) {
        var bytes = snapshot.data;
        var measuring = snapshot.connectionState != ConnectionState.done;
        if ((widget.shown, bytes) case (final shown?, final measured?)) {
          final worked = shown(measured);
          bytes = worked.bytes;
          measuring = measuring || worked.pending;
        }
        final size = switch (bytes) {
          null => measuring ? l.settingsDataMeasuring : l.settingsDataUnknown,
          _ => formatBytes(bytes, l.localeName),
        };
        final detail = _cleared && bytes == 0
            ? l.settingsDataCleared
            : _cleared && bytes != null
            ? widget.keptDescription ?? widget.description
            : widget.description;
        final warning = widget.warning;
        return SetupRowFrame(
          leading: leading == null ? null : Icon(leading),
          title: Text(widget.title),
          subtitle: Text(
            _busy
                ? l.settingsDataClearing
                : _failed
                ? l.settingsDataError
                : '$size · ${warning ?? detail}',
            style: (_failed || warning != null) && !_busy
                ? TextStyle(color: Theme.of(context).colorScheme.error)
                : null,
          ),
          // Off while measuring or empty; an unreadable size may still hold data.
          trailing: widget.readOnly
              ? null
              : _busy
              ? KSpinner(label: l.settingsDataClearing)
              : KIconButton(
                  icon: KIcons.delete,
                  tooltip: widget.clearLabel ?? widget.title,
                  onPressed: widget.locked || measuring || bytes == 0
                      ? null
                      : () => _clear(bytes),
                ),
        );
      },
    );
  }
}
