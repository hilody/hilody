import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../plugins/state/plugin_store_providers.dart';
import '../../domain/contract/online_card.dart';

/// The name of install [installId]'s source, watched for [card] only when its
/// lines show it: a track never does, so it does not rebuild with the plugin.
/// '' while the name is unknown.
String watchOnlineSourceName(
  WidgetRef ref,
  String installId,
  OnlineCard card,
) => card.kind == OnlineCardKind.track
    ? ''
    : ref.watch(
            installedPluginProvider(installId).select((p) => p.value?.name),
          ) ??
          '';
