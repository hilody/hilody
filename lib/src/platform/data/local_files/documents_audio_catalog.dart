import '../../domain/local_audio_catalog.dart';
import '../ios_documents.dart';
import 'file_tree_audio_catalog.dart';

/// [LocalAudioCatalog] for iOS: music lives in the app's `Documents` folder,
/// where the user copies it with the Files app. No other folder can be chosen.
class DocumentsAudioCatalog extends FileTreeAudioCatalog {
  DocumentsAudioCatalog({super.runner, this.documentsPath = iosDocumentsPath});

  final Future<String> Function() documentsPath;

  @override
  Set<String> mountPoints() => const {};

  @override
  FolderChoice get folderChoice => FolderChoice.fixedFolder;

  @override
  Future<String?> suggestedMusicFolder() => documentsPath();

  @override
  Future<String?> pickFolder({String? initialDirectory}) =>
      throw UnsupportedError('iOS has one music folder');
}
