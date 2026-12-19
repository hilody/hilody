import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Store and removal actions for the seek bar skins page; wired by the skin
/// store and install flows in phase 6 (tests supply fakes).
class SeekBarSkinActions {
  const SeekBarSkinActions({this.onOpenStore, this.onRemoveSkin});

  /// Opens the skin store pre-filtered to seek bar skins ("Cửa hàng" and "+ Thêm").
  final void Function(BuildContext context)? onOpenStore;

  /// Runs the confirmation and removal flow for [installId] (🗑 in the skin's
  /// customise sheet).
  final void Function(BuildContext context, String installId)? onRemoveSkin;
}

/// Actions used by `SeekBarSkinsPage`; left unwired until phase 6 connects the
/// skin store and install layer.
final seekBarSkinActionsProvider = Provider<SeekBarSkinActions>(
  (_) => const SeekBarSkinActions(),
);
