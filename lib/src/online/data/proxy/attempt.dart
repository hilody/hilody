import '../../../playback/domain/remote_playback.dart';

/// How one try of a body ended.
sealed class Attempt {
  const Attempt();
}

/// The try did what it was for.
final class AttemptDone extends Attempt {
  const AttemptDone();
}

/// The body is over (stopped, ended, cut already): nothing to recover.
final class AttemptOver extends Attempt {
  const AttemptOver();
}

/// The try failed. [gen] is the answer generation its request used;
/// [transient] retries whatever the class (a read of 0 bytes, an early end);
/// [spent] says the request budget ran out.
final class Setback extends Attempt {
  const Setback(
    this.failure, {
    required this.gen,
    this.transient = false,
    this.spent = false,
  });

  final RemoteFailure failure;
  final int gen;
  final bool transient;
  final bool spent;
}
