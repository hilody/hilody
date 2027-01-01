part of 'source_port_impl.dart';

extension _SourcePageReads on SourcePortImpl {
  Future<SourceAnswer> _runBrowsePage({
    required SourceInfo info,
    required DeclaredScripts scripts,
    required SourcePage page,
    required String? value,
    required String? valueTitle,
    required ({String script, String input})? scriptRef,
    required _SeedFound? seed,
    required String? nextToken,
    required int limit,
    required RunCancel cancel,
    required bool Function() isTimedOut,
    required SourceCallCtx ctx,
    required _SentTracker tracker,
  }) async {
    final client = readBrowseClient();
    switch (page) {
      case SourcePage.home:
        return _runHome(
          info: info,
          scripts: scripts,
          client: client,
          limit: limit,
          cancel: cancel,
          isTimedOut: isTimedOut,
          ctx: ctx,
          tracker: tracker,
        );
      case SourcePage.genres:
        final result = await client.genres(
          scripts,
          cancel: cancel,
          aiOptions: tracker.options(
            pageLabel: 'genres',
            maxWait: queueMaxWait,
          ),
        );
        return switch (result) {
          OnlineOk(:final value) => _materializeGenres(
            info: info,
            read: value,
            tracker: tracker,
          ),
          OnlineFailed(:final failure) => _failedFromOnline(failure, tracker),
          OnlineAbandoned() => _abandoned(
            isTimedOut: isTimedOut,
            ctx: ctx,
            tracker: tracker,
          ),
        };
      case SourcePage.genre:
      case SourcePage.tab:
        final call = ScriptCall(
          installId: scripts.installId,
          // A genre handle of an older chat names the script without its role.
          script: page == SourcePage.genre ? 'music.genre' : scriptRef!.script,
          input: scriptRef!.input,
        );
        final OnlineResult<PageRead> result;
        try {
          result = await client.page(
            scripts,
            call,
            next: nextToken,
            cancel: cancel,
            aiOptions: tracker.options(
              pageLabel: page.wire,
              itemTitle: valueTitle,
              maxWait: queueMaxWait,
            ),
          );
        } on ArgumentError {
          return SourceRefused(refNotFromResultText, sent: tracker.finish());
        }
        return switch (result) {
          OnlineOk(:final value) => _materializePage(
            info: info,
            page: value.page,
            limit: limit,
            includeNext: true,
            cancel: cancel,
            isTimedOut: isTimedOut,
            ctx: ctx,
            tracker: tracker,
          ),
          OnlineFailed(:final failure) => _failedFromOnline(failure, tracker),
          OnlineAbandoned() => _abandoned(
            isTimedOut: isTimedOut,
            ctx: ctx,
            tracker: tracker,
          ),
        };
      case SourcePage.album:
      case SourcePage.playlist:
      case SourcePage.artist:
        final OnlineResult<DetailRead> result;
        try {
          final opts = tracker.options(
            pageLabel: page.wire,
            itemTitle: valueTitle,
            maxWait: queueMaxWait,
          );
          result = switch (page) {
            SourcePage.album => await client.album(
              scripts,
              value!,
              next: nextToken,
              albumTitle: valueTitle,
              cancel: cancel,
              aiOptions: opts,
            ),
            SourcePage.playlist => await client.playlist(
              scripts,
              value!,
              next: nextToken,
              cancel: cancel,
              aiOptions: opts,
            ),
            SourcePage.artist => await client.artist(
              scripts,
              value!,
              next: nextToken,
              cancel: cancel,
              aiOptions: opts,
            ),
            _ => throw StateError('unreachable'),
          };
        } on ArgumentError {
          return SourceRefused(
            'invalid source item id',
            sent: tracker.finish(),
          );
        }
        final cardKind = switch (page) {
          SourcePage.album => OnlineCardKind.album,
          SourcePage.playlist => OnlineCardKind.playlist,
          SourcePage.artist => OnlineCardKind.artist,
          _ => throw StateError('unreachable'),
        };
        return switch (result) {
          OnlineOk(:final value) => _materializeDetail(
            info: info,
            kind: cardKind,
            detail: value.detail,
            limit: limit,
            cancel: cancel,
            isTimedOut: isTimedOut,
            ctx: ctx,
            tracker: tracker,
          ),
          OnlineFailed(:final failure) => _failedFromOnline(failure, tracker),
          OnlineAbandoned() => _abandoned(
            isTimedOut: isTimedOut,
            ctx: ctx,
            tracker: tracker,
          ),
        };
      case SourcePage.related:
        final OnlineResult<PageRead> result;
        try {
          result = await client.related(
            scripts,
            seed!.itemId,
            next: nextToken,
            cancel: cancel,
            aiOptions: tracker.options(
              pageLabel: 'related',
              itemTitle: seed.title,
              maxWait: queueMaxWait,
            ),
          );
        } on ArgumentError {
          return SourceRefused(
            'invalid source item id',
            sent: tracker.finish(),
          );
        }
        return switch (result) {
          OnlineOk(:final value) => _materializePage(
            info: info,
            page: value.page,
            limit: limit,
            includeNext: true,
            cancel: cancel,
            isTimedOut: isTimedOut,
            ctx: ctx,
            tracker: tracker,
          ),
          OnlineFailed(:final failure) => _failedFromOnline(failure, tracker),
          OnlineAbandoned() => _abandoned(
            isTimedOut: isTimedOut,
            ctx: ctx,
            tracker: tracker,
          ),
        };
    }
  }

  Future<SourceAnswer> _runHome({
    required SourceInfo info,
    required DeclaredScripts scripts,
    required OnlineBrowseClient client,
    required int limit,
    required RunCancel cancel,
    required bool Function() isTimedOut,
    required SourceCallCtx ctx,
    required _SentTracker tracker,
  }) async {
    final result = await client.home(
      scripts,
      cancel: cancel,
      aiOptions: tracker.options(pageLabel: 'home', maxWait: queueMaxWait),
    );
    switch (result) {
      case OnlineFailed(:final failure):
        return _failedFromOnline(failure, tracker);
      case OnlineAbandoned():
        return _abandoned(isTimedOut: isTimedOut, ctx: ctx, tracker: tracker);
      case OnlineOk(:final value):
        switch (value.answer) {
          case HomePage(:final page):
            return _materializePage(
              info: info,
              page: page,
              limit: limit,
              includeNext: false,
              cancel: cancel,
              isTimedOut: isTimedOut,
              ctx: ctx,
              tracker: tracker,
            );
          case HomeTabs(:final tabs):
            final tabRows = [
              for (final t in tabs)
                SourceTabRow(
                  value: encodeScriptCallHandleValue(
                    script: t.call.script,
                    input: t.call.input,
                  ),
                  title: t.title,
                ),
            ];
            if (tabs.isEmpty) {
              return SourceOk(
                sourceName: info.name,
                tabs: const [],
                sent: tracker.finish(),
              );
            }
            if (ctx.cancelled() || cancel.isCancelled || isTimedOut()) {
              return _abandoned(
                isTimedOut: isTimedOut,
                ctx: ctx,
                tracker: tracker,
              );
            }
            if (!tracker.canStartAnother) {
              return SourceOk(
                sourceName: info.name,
                tabs: tabRows,
                sent: tracker.finish(),
              );
            }
            final first = tabs.first;
            final OnlineResult<PageRead> tabResult;
            try {
              tabResult = await client.page(
                scripts,
                first.call,
                cancel: cancel,
                aiOptions: tracker.options(
                  pageLabel: 'tab',
                  itemTitle: first.title,
                  maxWait: queueMaxWait,
                ),
              );
            } on ArgumentError {
              return SourceOk(
                sourceName: info.name,
                tabs: tabRows,
                sent: tracker.finish(),
              );
            }
            switch (tabResult) {
              case OnlineOk(:final value):
                return _materializePage(
                  info: info,
                  page: value.page,
                  tabs: tabRows,
                  limit: limit,
                  includeNext: false,
                  cancel: cancel,
                  isTimedOut: isTimedOut,
                  ctx: ctx,
                  tracker: tracker,
                );
              case OnlineFailed(:final failure):
                final rateLimited =
                    failure.kind == OnlineFailureKind.rateLimited ||
                    failure.kind == OnlineFailureKind.paused;
                return SourceOk(
                  sourceName: info.name,
                  tabs: tabRows,
                  sent: tracker.finish(rateLimited: rateLimited),
                );
              case OnlineAbandoned():
                if (ctx.cancelled() || isTimedOut()) {
                  return _abandoned(
                    isTimedOut: isTimedOut,
                    ctx: ctx,
                    tracker: tracker,
                  );
                }
                return SourceOk(
                  sourceName: info.name,
                  tabs: tabRows,
                  sent: tracker.finish(),
                );
            }
        }
    }
  }

  SourceAnswer _materializeGenres({
    required SourceInfo info,
    required GenreListRead read,
    required _SentTracker tracker,
  }) {
    final genres = <SourceGenreRow>[
      for (final group in read.list.groups)
        for (final g in group.genres)
          SourceGenreRow(
            value: encodeScriptCallHandleValue(
              script: g.call.script,
              input: g.call.input,
            ),
            title: g.title,
          ),
    ];
    return SourceOk(
      sourceName: info.name,
      genres: genres,
      sent: tracker.finish(),
    );
  }
}
