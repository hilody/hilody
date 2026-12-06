import '../../domain/contract/online_card.dart';
import '../../domain/failure/online_failure.dart';

/// Where a pasted link stands.
sealed class LinkOpenState {
  const LinkOpenState();
}

/// The checks or the source's `resolve` are running.
class LinkChecking extends LinkOpenState {
  const LinkChecking();
}

/// The source cannot open this link (no pattern, no match, or it says so).
class LinkNoMatch extends LinkOpenState {
  const LinkNoMatch();
}

/// `resolve` failed in a way that may pass. [retryAt] and [span] are fixed
/// when the failure arrives (see `retryAtOf` / `rateSpanOf`).
class LinkFailed extends LinkOpenState {
  const LinkFailed(this.failure, {this.retryAt, this.span});

  final OnlineFailure failure;
  final DateTime? retryAt;
  final Duration? span;
}

/// The card the link stands for; [displayLink] is the link without its
/// scheme.
class LinkResolved extends LinkOpenState {
  const LinkResolved(this.card, this.displayLink);

  final OnlineCard card;
  final String displayLink;
}
