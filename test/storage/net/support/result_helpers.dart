import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/foundation/result.dart';
import 'package:kanaru/src/storage/domain/net/source_net_error.dart';

T okOf<T>(Result<T, SourceNetError> result) => switch (result) {
  Ok(:final value) => value,
  Err(:final error) => fail('expected an answer, got $error'),
};

SourceNetError errOf<T>(Result<T, SourceNetError> result) => switch (result) {
  Ok() => fail('expected an error, got an answer'),
  Err(:final error) => error,
};
