import 'package:flutter/widgets.dart' show BuildContext, Widget;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

final _log = Logger('extension');
final _failed = <String>{};

/// What an extension puts in the slot [name]. One that throws leaves the slot
/// empty, and is logged once: a page reads it on every build.
T? readSlot<T>(String name, T? Function() read) {
  try {
    return read();
  } on Object catch (e) {
    if (_failed.add(name)) _log.warning('$name failed: ${e.runtimeType}');
    return null;
  }
}

/// A block an extension puts on the page of an installed plugin, right under
/// the head card; null for a plugin it has nothing to say about. Null by
/// default; an extension overrides it.
final pluginPageSlotProvider = Provider.autoDispose.family<Widget?, String>(
  (ref, installId) => null,
);

/// The words of the info frame on the install screen.
typedef PluginInstallNote = ({String title, String message});

/// What an extension says before a package is installed, from the text of its
/// `plugin.json`; null for no frame. Null by default; an extension overrides it.
final pluginInstallNoteProvider =
    Provider<
      PluginInstallNote? Function(BuildContext context, String manifestJson)
    >(
      (ref) =>
          (_, _) => null,
    );
