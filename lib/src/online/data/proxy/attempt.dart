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
/// [spent] says the request budget ran out; [partial] says the failure is
/// about one part of the stream and the rest may be fine, so a cut does not
/// mark the stream dead.
final class Setback extends Attempt {
  const Setback(
    this.failure, {
    required this.gen,
    this.transient = false,
    this.spent = false,
    this.partial = false,
  });

  final RemoteFailure failure;
  final int gen;
  final bool transient;
  final bool spent;
  final bool partial;
}
