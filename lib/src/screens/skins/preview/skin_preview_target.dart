import '../../../platform/domain/document_picker.dart';
import '../../../plugins/domain/skins/skin_store_models.dart';

/// Input to `SkinPreviewPage` (Xem thử): an installed skin id, a catalog store
/// entry (not installed or updatable), or a picked local `.zip` document.
sealed class SkinPreviewTarget {
  const SkinPreviewTarget({this.part});

  /// The part to show first; null shows the package's first one.
  final String? part;
}

/// Preview an already-installed skin by its [installId].
final class InstalledSkinPreviewTarget extends SkinPreviewTarget {
  const InstalledSkinPreviewTarget(this.installId, {super.part});

  final String installId;
}

/// Preview a skin from the store catalog (downloads zip into memory when not
/// installed; installs those exact bytes on "Cài và dùng").
final class CatalogSkinPreviewTarget extends SkinPreviewTarget {
  const CatalogSkinPreviewTarget(this.item, {super.part});

  final SkinStoreItem item;
}

/// Preview a picked local `.zip` skin file (reads into memory; installs those
/// exact bytes with origin `file` on "Cài và dùng").
final class FileSkinPreviewTarget extends SkinPreviewTarget {
  const FileSkinPreviewTarget(this.document);

  final PickedDocument document;
}
