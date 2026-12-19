import 'ai_tool.dart';

/// Availability state of an installed music-source plugin.
enum SourceState { ready, locked, paused, needsSetup, broken }

/// Pages `browse_source` can request. Frozen wire names; may only grow.
enum SourcePage {
  home('home'),
  genres('genres'),
  genre('genre'),
  tab('tab'),
  album('album'),
  playlist('playlist'),
  artist('artist'),
  related('related');

  const SourcePage(this.wire);

  final String wire;

  static SourcePage? fromWire(String wire) {
    for (final v in values) {
      if (v.wire == wire) return v;
    }
    return null;
  }
}

/// Summary of one installed streaming source for `list_sources` and target
/// resolution.
class SourceInfo {
  const SourceInfo({
    required this.id,
    required this.name,
    required this.state,
    this.retryAfter,
    this.pages = const [],
    this.current = false,
  });

  final String id;
  final String name;
  final SourceState state;
  final Duration? retryAfter;
  final List<String> pages;
  final bool current;

  /// Whether this source declares support for [page]. `tab` handles come only
  /// from a `home` page, so `tab` is supported whenever `home` is.
  bool supportsPage(SourcePage page) => page == SourcePage.tab
      ? pages.contains('home') || pages.contains('tab')
      : pages.contains(page.wire);
}

/// Which source a `search` or `browse` call targets.
sealed class SourceTarget {
  const SourceTarget();

  /// Omitted `source`: uses the current source (or the seed track's install
  /// for `related`). Never silently switches when current is not ready.
  const factory SourceTarget.current() = CurrentSourceTarget;

  /// Model-provided install id or unique case-insensitive display name.
  const factory SourceTarget.named(String query) = NamedSourceTarget;

  /// Already-resolved install id.
  const factory SourceTarget.install(String installId) = InstallSourceTarget;
}

final class CurrentSourceTarget extends SourceTarget {
  const CurrentSourceTarget();
}

final class NamedSourceTarget extends SourceTarget {
  const NamedSourceTarget(this.query);

  final String query;
}

final class InstallSourceTarget extends SourceTarget {
  const InstallSourceTarget(this.installId);

  final String installId;
}

/// Outcome of resolving a [SourceTarget] against the installed [SourceInfo]s.
sealed class SourceResolution {
  const SourceResolution();
}

final class SourceResolved extends SourceResolution {
  const SourceResolved(this.info);

  final SourceInfo info;
}

final class SourceNotResolved extends SourceResolution {
  const SourceNotResolved(this.reason, {this.info});

  final String reason;

  /// Resolved non-ready source when resolution found a specific install.
  final SourceInfo? info;

  /// Refusal sent record preserving a paused target so the rest of the turn
  /// still refuses it even if the pause expires.
  ToolSent get refusalSent {
    final chosen = info;
    if (chosen != null && chosen.state == SourceState.paused) {
      return ToolSent.nothing(
        installId: chosen.id,
        source: chosen.name,
        rateLimited: true,
      );
    }
    return const ToolSent.nothing();
  }
}

/// Pure source resolution shared by `source_tools.dart` and
/// `source_port_impl.dart`.
SourceResolution resolveSourceInfo(
  List<SourceInfo> sources,
  SourceTarget target,
) {
  SourceInfo? chosen;
  var fromCurrent = false;
  switch (target) {
    case InstallSourceTarget(:final installId):
      for (final s in sources) {
        if (s.id == installId) {
          chosen = s;
          break;
        }
      }
      if (chosen == null) {
        return const SourceNotResolved('unknown source; call list_sources');
      }
    case NamedSourceTarget(:final query):
      final trimmed = query.trim();
      if (trimmed.isEmpty) {
        return const SourceNotResolved('unknown source; call list_sources');
      }
      for (final s in sources) {
        if (s.id == trimmed) {
          chosen = s;
          break;
        }
      }
      if (chosen == null) {
        final lower = trimmed.toLowerCase();
        final matches = [
          for (final s in sources)
            if (s.name.toLowerCase() == lower) s,
        ];
        if (matches.isEmpty) {
          return const SourceNotResolved('unknown source; call list_sources');
        }
        if (matches.length > 1) {
          return const SourceNotResolved(
            'ambiguous source name; use sourceId from list_sources',
          );
        }
        chosen = matches.single;
      }
    case CurrentSourceTarget():
      fromCurrent = true;
      for (final s in sources) {
        if (s.current) {
          chosen = s;
          break;
        }
      }
      if (chosen == null) {
        return const SourceNotResolved(
          'no source available; call list_sources',
        );
      }
  }
  if (chosen.state != SourceState.ready) {
    return SourceNotResolved(
      sourceStateRefusal(
        chosen.state,
        retryAfter: chosen.retryAfter,
        hintList: fromCurrent,
      ),
      info: chosen,
    );
  }
  return SourceResolved(chosen);
}

/// Short English refusal wording for a non-ready [SourceState].
String sourceStateRefusal(
  SourceState state, {
  Duration? retryAfter,
  bool hintList = false,
}) {
  final base = switch (state) {
    SourceState.ready => 'source is ready',
    SourceState.locked => 'source is locked (Free allows 2 sources)',
    SourceState.paused => _pausedText(retryAfter),
    SourceState.needsSetup => 'source needs setup',
    SourceState.broken => 'source is broken',
  };
  return hintList ? '$base; call list_sources' : base;
}

String _pausedText(Duration? retryAfter) {
  final secs = retryAfter == null ? 0 : retryAfter.inSeconds;
  if (secs > 0) {
    return 'source is paused (retry after $secs s; do not retry this turn)';
  }
  return 'source is paused (do not retry this turn)';
}
