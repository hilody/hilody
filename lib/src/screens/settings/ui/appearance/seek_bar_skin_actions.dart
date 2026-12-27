import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../playback/state/installed_skin_seek_styles_provider.dart';
import '../../../../plugins/state/skins/skin_ops.dart';
import '../../../../plugins/state/skins/skin_views_provider.dart';
import '../../../skins/flows/skin_remove_flow.dart';
import '../../../skins/skin_paths.dart';

/// Store and removal actions for the seek bar skins page (tests may supply
/// fakes by overriding [seekBarSkinActionsProvider]).
class SeekBarSkinActions {
  const SeekBarSkinActions({this.onOpenStore, this.onRemoveSkin});

  /// Opens the skin store pre-filtered to seek bar skins ("Cửa hàng" and "+ Thêm").
  final void Function(BuildContext context)? onOpenStore;

  /// Runs the confirmation and removal flow for [installId] (🗑 in the skin's
  /// Tuỳ chỉnh block or in the dialog of an unreadable skin).
  final void Function(BuildContext context, String installId)? onRemoveSkin;
}

/// Actions used by `SeekBarSkinsPage`: opens `SkinPaths.store` (pre-filtered
/// to seek bar skins) and runs `removeSkinFlow`.
final seekBarSkinActionsProvider = Provider<SeekBarSkinActions>(
  _wiredSeekBarSkinActions,
);

SeekBarSkinActions _wiredSeekBarSkinActions(Ref ref) => SeekBarSkinActions(
  onOpenStore: (context) => unawaited(context.push(SkinPaths.store)),
  onRemoveSkin: (context, installId) {
    final name =
        ref
            .read(installedSkinSeekStylesProvider)
            .value
            ?.byId[installId]
            ?.name ??
        ref
            .read(installedSkinsProvider)
            .value
            ?.where((v) => v.installId == installId)
            .firstOrNull
            ?.name ??
        installId;
    unawaited(
      removeSkinFlow(
        context,
        ref.read(skinOpsProvider),
        installId: installId,
        name: name,
      ),
    );
  },
);
