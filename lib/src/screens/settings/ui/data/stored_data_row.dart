import 'package:hilody_ui/hilody_ui.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../foundation/domain/stored_data.dart';
import '../../../../library/ui/info/song_info_formats.dart';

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
  final String title;
  final String description;
  final String confirmTitle;
  final String confirmMessage;

  @override
  State<StoredDataRow> createState() => _StoredDataRowState();
}

class _StoredDataRowState extends State<StoredDataRow> {
  late Future<int> _size = widget.data.sizeBytes();
  bool _busy = false;
  bool _cleared = false;
  bool _failed = false;

  @override
  void didUpdateWidget(StoredDataRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.data != oldWidget.data) {
      _size = widget.data.sizeBytes();
      _cleared = _failed = _busy = false;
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
      _size = data.sizeBytes();
    });
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return SetupRowFrame(
      leading: const Icon(KIcons.delete),
      title: Text(widget.title),
      subtitle: FutureBuilder<int>(
        future: _size,
        builder: (context, snapshot) {
          final bytes = snapshot.data;
          final size = switch (bytes) {
            null => snapshot.hasError ? l.settingsDataUnknown : '…',
            0 => '0 KB',
            _ => formatBytes(bytes, l.localeName),
          };
          final detail = _failed
              ? l.settingsDataError
              : _cleared && bytes == 0
              ? l.settingsDataCleared
              : widget.description;
          return Text('$size · $detail');
        },
      ),
      trailing: FilledButton.tonal(
        onPressed: _busy ? null : _clear,
        child: Text(l.settingsDataClear),
      ),
    );
  }
}
