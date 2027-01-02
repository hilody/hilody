import 'package:drift/native.dart';

import '../../database/database.dart';

/// A throwaway database in memory, for one plugin review: nothing said in a
/// review is ever written to disk or shows in the chat history.
AppDatabase openReviewDatabase() =>
    AppDatabase(NativeDatabase.memory(setup: configureConnection));
