import 'package:hilody_ui/hilody_ui.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../foundation/domain/stored_data.dart';
import '../../../../foundation/format/size_text.dart';

/// A removable storage category with its size and a non-destructive confirmation.
class StoredDataRow extends StatefulWidget {
  const StoredDataRow({
    super.key,
    required this.data,
    required this.title,
    required this.description,
    required this.confirmTitle,
    required this.confirmMessage,
  });

  final StoredData data;
  /// Also the trash button's name: word it as the action ("Clear the cache").
  final String title;
  final String description;
  final String confirmTitle;
  final String confirmMessage;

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
    }
  }

  Future<int?> _measure() async {
    final data = widget.data;
    try {
      return await data.sizeBytes();
    } on Object catch (error, stack) {
      Logger('settings.storage').warning('Measure ${data.id}', error, stack);
      return null;
    }
  }

  Future<void> _clear() async {
    final data = widget.data;
    final confirmed = await confirmAction(
      context,
      title: widget.confirmTitle,
      message: widget.confirmMessage,
      confirmLabel: AppLocalizations.of(context).settingsDataClear,
    );
    if (!confirmed || !mounted || widget.data != data) return;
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
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return FutureBuilder<int?>(
      future: _size,
      builder: (context, snapshot) {
        final bytes = snapshot.data;
        final measuring = snapshot.connectionState != ConnectionState.done;
        final size = switch (bytes) {
          null => measuring ? '…' : l.settingsDataUnknown,
          _ => formatBytes(bytes, l.localeName),
        };
        final detail = _failed
            ? l.settingsDataError
            : _cleared && bytes == 0
            ? l.settingsDataCleared
            : widget.description;
        return SetupRowFrame(
          title: Text(widget.title),
          subtitle: Text(
            '$size · $detail',
            style: _failed
                ? TextStyle(color: Theme.of(context).colorScheme.error)
                : null,
          ),
          // Off while measuring or empty; an unreadable size may still hold data.
          trailing: KIconButton(
            icon: KIcons.delete,
            tooltip: widget.title,
            onPressed: _busy || measuring || bytes == 0 ? null : _clear,
          ),
        );
      },
    );
  }
}
