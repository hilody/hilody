part of 'source_tools.dart';

class BrowseSourceTool extends AiTool {
  const BrowseSourceTool();

  @override
  String get name => 'browse_source';

  @override
  String get description =>
      'Browses one page of an installed online music source: home, genres, '
      'genre, tab, album, playlist, artist, or related. Pass `ref` (handle '
      'copied from a previous result) for genre, tab, album, playlist, or '
      'artist; pass `trackId` (Hilody song id) for related. Song rows in '
      '`items` are "trackId|title|artist|album|durationSec|plays" (`trackId` '
      'works with play_tracks, queue_tracks, and playlist tools; `plays` is '
      'the play count reported by the source, empty when unknown). '
      '`collections` rows '
      'are "ref|kind|title|artist"; `genres` and `tabs` rows are "ref|title". '
      '`tabs` are the tabs of `home` and, on any page, the sections that can be '
      'opened in full with `page: tab`. '
      '`info` gives title, artist, year, trackCount. `cut` counts cards '
      'dropped past `limit`; copy `next` to fetch the next page.';

  @override
  AiToolGroup get group => AiToolGroup.onlineSources;

  @override
  Map<String, Object?> get parameters => objectSchema(
    {
      'page': {
        'type': 'string',
        'enum': const [
          'home',
          'genres',
          'genre',
          'tab',
          'album',
          'playlist',
          'artist',
          'related',
        ],
        'description': 'Page to browse.',
      },
      'source': {
        'type': 'string',
        'description':
            'Optional sourceId or unique source name from list_sources. '
            'Defaults to the current source (or the seed song source for '
            'related).',
      },
      'ref': {
        'type': 'string',
        'description':
            'Handle copied from a previous result; required for genre, tab, '
            'album, playlist, and artist.',
      },
      'trackId': {
        'type': 'integer',
        'minimum': 1,
        'description':
            'Hilody song id of an online song; required for related.',
      },
      'limit': limitProperty(
        sourcePageMax,
        description: 'Max total rows (songs + collections), 1-50, default 20.',
      ),
      'next': {
        'type': 'string',
        'description':
            'Optional next-page handle copied from a previous result.',
      },
    },
    required: const ['page'],
  );

  @override
  Future<ToolOutcome> call(Map<String, Object?> args, ToolEnv env) async {
    final deadlineAt = env.now().add(sourcePortDeadline);
    final page = SourcePage.fromWire(args.string('page')!);
    if (page == null) {
      return const ToolOutcome.error(
        'page not supported',
        sent: ToolSent.nothing(),
      );
    }
    final sourceArg = args.string('source');
    final refHandle = args.string('ref');
    final trackId = args['trackId'] as int?;
    final nextHandle = args.string('next');
    final limit = args.intOr('limit', sourcePageDefault);

    final argError = _validateBrowsePageArgs(
      page,
      refHandle: refHandle,
      trackId: trackId,
      nextHandle: nextHandle,
    );
    if (argError != null) {
      return ToolOutcome.error(argError, sent: const ToolSent.nothing());
    }

    final SourceInfo info;
    if (page == SourcePage.related) {
      final seed = await env.sources.seedTrack(trackId!);
      final String seedInstallId;
      switch (seed) {
        case SeedTrackNotFound():
          return const ToolOutcome.error(
            'not found (online results expire after a day; search again)',
            sent: ToolSent.nothing(),
          );
        case SeedTrackNotOnline():
          return const ToolOutcome.error(
            'track is not from an online source',
            sent: ToolSent.nothing(),
          );
        case SeedTrackFound(:final installId):
          seedInstallId = installId;
      }

      final List<SourceInfo> list;
      try {
        list = await env.sources.sources();
      } on SourcePortUnavailable catch (e) {
        return ToolOutcome.error(e.message, sent: const ToolSent.nothing());
      }

      final resolution = resolveSourceInfo(
        list,
        sourceArg == null
            ? SourceTarget.install(seedInstallId)
            : SourceTarget.named(sourceArg),
      );
      if (resolution is SourceNotResolved) {
        return ToolOutcome.error(
          resolution.reason,
          sent: resolution.refusalSent,
        );
      }
      info = (resolution as SourceResolved).info;
      if (info.id != seedInstallId) {
        return ToolOutcome.error(
          'track does not belong to source ${sanitizeSourceHeadText(info.name)}',
          sent: ToolSent.nothing(installId: info.id, source: info.name),
        );
      }
    } else {
      final List<SourceInfo> list;
      try {
        list = await env.sources.sources();
      } on SourcePortUnavailable catch (e) {
        return ToolOutcome.error(e.message, sent: const ToolSent.nothing());
      }
      final resolution = resolveSourceInfo(
        list,
        sourceArg == null
            ? const SourceTarget.current()
            : SourceTarget.named(sourceArg),
      );
      if (resolution is SourceNotResolved) {
        return ToolOutcome.error(
          resolution.reason,
          sent: resolution.refusalSent,
        );
      }
      info = (resolution as SourceResolved).info;
    }

    if (!info.supportsPage(page)) {
      return ToolOutcome.error(
        'page ${page.wire} is not supported by '
        '${sanitizeSourceHeadText(info.name)}',
        sent: ToolSent.nothing(installId: info.id, source: info.name),
      );
    }

    final usage = await env.turnUsage();
    final capError = _checkTurnCap(usage, info);
    if (capError != null) return capError;

    // Read conversation handles at most once per tool call.
    SentHandle? resolvedRef;
    String? resolvedNext;
    SourceNextOrigin? nextOrigin;
    if (refHandle != null || nextHandle != null) {
      final refs = await env.sourceRefs();
      if (refHandle != null) {
        resolvedRef = resolveSourceItemHandle(
          refs,
          installId: info.id,
          handle: refHandle,
          expectedKind: page.wire,
        );
        if (resolvedRef == null) {
          return ToolOutcome.error(
            refNotFromResultText,
            sent: ToolSent.nothing(installId: info.id, source: info.name),
          );
        }
      }
      nextOrigin = _browseNextOrigin(
        page,
        resolvedRef: resolvedRef,
        trackId: trackId,
      );
      if (nextHandle != null) {
        resolvedNext = nextOrigin == null
            ? null
            : resolveSourceNextHandle(
                refs,
                installId: info.id,
                handle: nextHandle,
                expectedOrigin: nextOrigin,
              );
        if (resolvedNext == null) {
          return ToolOutcome.error(
            refNotFromResultText,
            sent: ToolSent.nothing(installId: info.id, source: info.name),
          );
        }
      }
    } else {
      nextOrigin = _browseNextOrigin(
        page,
        resolvedRef: resolvedRef,
        trackId: trackId,
      );
    }

    if (!deadlineAt.isAfter(env.now())) {
      return ToolOutcome.error(
        sourceFailureText(SourceFailureKind.timeout),
        sent: ToolSent.nothing(installId: info.id, source: info.name),
      );
    }

    final answer = await env.sources.browse(
      SourceTarget.install(info.id),
      page,
      value: resolvedRef?.value,
      valueTitle: resolvedRef?.title,
      seedTrackId: trackId,
      nextToken: resolvedNext,
      limit: limit,
      ctx: SourceCallCtx(
        cancelled: env.cancelled,
        recordSent: env.recordSent,
        pickRows: pickSourceRows,
        usage: usage,
        deadlineAt: deadlineAt,
      ),
    );
    return _answerToOutcome(
      answer,
      limit: limit,
      rowId: env.callRowId,
      nextOrigin: nextOrigin,
    );
  }
}

SourceNextOrigin? _browseNextOrigin(
  SourcePage page, {
  required SentHandle? resolvedRef,
  required int? trackId,
}) => switch (page) {
  SourcePage.home || SourcePage.genres => null,
  SourcePage.related =>
    trackId == null
        ? null
        : SourceNextOrigin(page: page.wire, target: '$trackId'),
  SourcePage.genre ||
  SourcePage.tab ||
  SourcePage.album ||
  SourcePage.playlist ||
  SourcePage.artist =>
    resolvedRef == null
        ? null
        : SourceNextOrigin(page: page.wire, target: resolvedRef.value),
};

String? _validateBrowsePageArgs(
  SourcePage page, {
  required String? refHandle,
  required int? trackId,
  required String? nextHandle,
}) {
  switch (page) {
    case SourcePage.home:
    case SourcePage.genres:
      if (refHandle != null) return '${page.wire} does not take ref';
      if (trackId != null) return '${page.wire} does not take trackId';
      if (nextHandle != null) return '${page.wire} does not support next';
      return null;
    case SourcePage.genre:
    case SourcePage.tab:
    case SourcePage.album:
    case SourcePage.playlist:
    case SourcePage.artist:
      if (refHandle == null || refHandle.trim().isEmpty) {
        return '${page.wire} requires ref from a previous result';
      }
      if (trackId != null) return '${page.wire} does not take trackId';
      return null;
    case SourcePage.related:
      if (trackId == null) return 'related requires trackId';
      if (refHandle != null) return 'related does not take ref';
      return null;
  }
}
