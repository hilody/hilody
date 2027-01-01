part of 'source_port_impl.dart';

extension _SourcePortExecution on SourcePortImpl {
  Future<SourceAnswer> _withCancelScope(
    SourceCallCtx ctx,
    DateTime deadlineAt,
    Future<SourceAnswer> Function(RunCancel cancel, bool Function() isTimedOut)
    body,
  ) async {
    final cancel = RunCancel();
    var timedOut = false;
    bool isExpired() => timedOut || !deadlineAt.isAfter(_now());

    // shortcut: polls the tool's cancel flag, replace with a cancel token on ToolEnv if a second network tool needs it
    final poll = Timer.periodic(cancelPollInterval, (_) {
      if (ctx.cancelled()) cancel.cancel();
    });
    final remaining = deadlineAt.difference(_now());
    Timer? deadline;
    if (remaining <= Duration.zero) {
      timedOut = true;
      cancel.cancel();
    } else {
      deadline = Timer(remaining, () {
        timedOut = true;
        cancel.cancel();
      });
    }
    try {
      return await body(cancel, isExpired);
    } finally {
      poll.cancel();
      deadline?.cancel();
    }
  }

  SourceAnswer _failedFromOnline(OnlineFailure failure, _SentTracker tracker) {
    final isRateLimited =
        failure.kind == OnlineFailureKind.rateLimited ||
        failure.kind == OnlineFailureKind.paused;
    final retryAfter = switch (failure.kind) {
      OnlineFailureKind.paused when failure.until != null =>
        failure.until!.difference(_now()),
      _ => failure.retryAfter,
    };
    final kind = switch (failure.kind) {
      OnlineFailureKind.network => SourceFailureKind.network,
      OnlineFailureKind.busy => SourceFailureKind.busy,
      OnlineFailureKind.timeout => SourceFailureKind.timeout,
      OnlineFailureKind.rateLimited => SourceFailureKind.rateLimited,
      OnlineFailureKind.paused => SourceFailureKind.paused,
      OnlineFailureKind.needsConfig => SourceFailureKind.needsSetup,
      OnlineFailureKind.authFailed ||
      OnlineFailureKind.authRequired => SourceFailureKind.needsSetup,
      OnlineFailureKind.invalidOutput => SourceFailureKind.invalidOutput,
      OnlineFailureKind.gone => SourceFailureKind.notFound,
      OnlineFailureKind.unsupported ||
      OnlineFailureKind.restricted ||
      OnlineFailureKind.live => SourceFailureKind.unsupported,
      OnlineFailureKind.noScript => SourceFailureKind.lockedOrUnavailable,
      OnlineFailureKind.pluginChanged => SourceFailureKind.sourceChanged,
      OnlineFailureKind.server ||
      OnlineFailureKind.insecure => SourceFailureKind.server,
      OnlineFailureKind.blockedHost ||
      OnlineFailureKind.pluginMissing ||
      OnlineFailureKind.internal => SourceFailureKind.broken,
    };
    return SourceFailed(
      kind: kind,
      retryAfter: retryAfter != null && retryAfter > Duration.zero
          ? retryAfter
          : null,
      sent: tracker.finish(rateLimited: isRateLimited),
    );
  }

  SourceAnswer _abandoned({
    required bool Function() isTimedOut,
    required SourceCallCtx ctx,
    required _SentTracker tracker,
  }) {
    final kind = isTimedOut()
        ? SourceFailureKind.timeout
        : ctx.cancelled()
        ? SourceFailureKind.cancelled
        : SourceFailureKind.aborted;
    return SourceFailed(kind: kind, sent: tracker.finish());
  }
}

/// Tracks committed starts, contacted hosts, and rate-limit state for one
/// source tool call (including multi-run `home` + first tab and priority-cut
/// queue retries).
class _SentTracker {
  _SentTracker({
    required this.installId,
    required this.sourceName,
    required this.ctx,
    required this.isExpired,
  });

  final String installId;
  final String sourceName;
  final SourceCallCtx ctx;
  final bool Function() isExpired;

  final List<SentRun> _committedRuns = [];
  final List<String> _hosts = [];
  bool _hostsMore = false;
  bool _rateLimited = false;

  bool get canStartAnother =>
      !_rateLimited &&
      !isExpired() &&
      ctx.usage.canRunSource(installId, count: _committedRuns.length + 1);

  AiRunOptions options({
    required String? pageLabel,
    String? itemTitle,
    required Duration maxWait,
  }) => AiRunOptions(
    yieldsToPriority: true,
    maxWait: maxWait,
    refreshAlbums: false,
    onStart: (request) async {
      if (ctx.cancelled() || isExpired() || _rateLimited) return false;
      final run = _sentRunFromRequest(
        request,
        pageLabel: pageLabel,
        itemTitle: itemTitle,
      );
      final candidate = [..._committedRuns, run];
      if (!ctx.usage.canRunSource(installId, count: candidate.length)) {
        return false;
      }
      final accepted = await ctx.recordSent(
        ToolSent(
          state: SentState.started,
          installId: installId,
          source: sourceName,
          runs: candidate,
        ),
      );
      if (!accepted) return false;
      _committedRuns.add(run);
      if (ctx.cancelled() || isExpired()) return false;
      return true;
    },
    onFinish: (outcome) {
      if (outcome.hostsMore) _hostsMore = true;
      for (final host in outcome.contactedHosts) {
        if (!_hosts.contains(host)) {
          if (_hosts.length >= JobContext.maxContactedHosts) {
            _hostsMore = true;
          } else {
            _hosts.add(host);
          }
        }
      }
      if (outcome is RunPaused ||
          (outcome is RunScriptError &&
              outcome.kind == RunErrorKind.rateLimited) ||
          (outcome is RunOk && outcome.rateLimitSeen != null)) {
        _rateLimited = true;
      }
    },
  );

  ToolSent finish({bool rateLimited = false}) {
    final limited = _rateLimited || rateLimited;
    if (_committedRuns.isEmpty) {
      return ToolSent.nothing(
        installId: installId,
        source: sourceName,
        rateLimited: limited,
      );
    }
    return ToolSent(
      state: SentState.finished,
      installId: installId,
      source: sourceName,
      hosts: List<String>.unmodifiable(_hosts),
      hostsMore: _hostsMore,
      runs: List<SentRun>.unmodifiable(_committedRuns),
      rateLimited: limited,
    );
  }
}

SentRun _sentRunFromRequest(
  PluginRunRequest request, {
  required String? pageLabel,
  String? itemTitle,
}) {
  final fields = <SentField>[];
  final rawInput = request.input;
  if (rawInput is Map) {
    if (rawInput.isEmpty) {
      if (pageLabel != null) {
        fields.add(SentField(label: 'page', value: pageLabel));
      }
    } else {
      for (final entry in rawInput.entries) {
        final key = '${entry.key}';
        final raw = entry.value;
        final value = raw is String ? raw : jsonEncode(raw);
        final label = switch (key) {
          'query' => 'query',
          'next' => 'next page',
          // The last part: names stored by older chats have no role.
          'id' => switch (request.script.split('.').last) {
            'album' => 'album id',
            'playlist' => 'playlist id',
            'artist' => 'artist id',
            'related' => 'seed id',
            _ => 'id',
          },
          'input' => switch (pageLabel) {
            'genre' => 'genre',
            _ => 'page',
          },
          _ => key,
        };
        fields.add(SentField(label: label, value: value));
      }
      if (itemTitle != null && itemTitle.isNotEmpty) {
        fields.add(SentField(label: 'title', value: itemTitle));
      }
    }
  } else if (rawInput != null) {
    fields.add(
      SentField(
        label: 'input',
        value: rawInput is String ? rawInput : jsonEncode(rawInput),
      ),
    );
  } else if (pageLabel != null) {
    fields.add(SentField(label: 'page', value: pageLabel));
  }
  return SentRun(script: request.script, fields: fields);
}
