import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../database/state/database_providers.dart';
import '../data/info/unreadable_files_query.dart';
import '../domain/info/unreadable_file.dart';

/// The local music files that could not be read.
final unreadableFilesProvider =
    StreamProvider.autoDispose<List<UnreadableFile>>(
      (ref) => watchUnreadableFiles(ref.watch(appDatabaseProvider)),
    );
