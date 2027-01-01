part of 'source_port_impl.dart';

sealed class _SeedDetail {
  const _SeedDetail();
}

final class _SeedFound extends _SeedDetail {
  const _SeedFound({required this.installId, required this.itemId, this.title});

  final String installId;
  final String itemId;
  final String? title;
}

final class _SeedNotOnline extends _SeedDetail {
  const _SeedNotOnline();
}

final class _SeedNotFound extends _SeedDetail {
  const _SeedNotFound();
}

extension _SourceSeedLookup on SourcePortImpl {
  Future<_SeedDetail> _lookupSeedTrack(int trackId) async {
    final rows = await readDb()
        .customSelect(
          'SELECT t.status, t.dup_hidden, t.locator, t.title, '
          's.kind AS source_kind, s.root AS source_root, '
          's.account AS source_account, s.deleted_at AS source_deleted_at '
          'FROM tracks t '
          'JOIN sources s ON s.id = t.source_id '
          'WHERE t.id = ?',
          variables: [Variable.withInt(trackId)],
        )
        .get();
    if (rows.isEmpty) return const _SeedNotFound();
    final r = rows.single;
    if (r.readNullable<int>('source_deleted_at') != null) {
      return const _SeedNotFound();
    }
    final status = r.read<String>('status');
    final dupHidden = r.read<int>('dup_hidden');
    if (status == TrackStatus.missing ||
        status == TrackStatus.hidden ||
        dupHidden != 0) {
      return const _SeedNotFound();
    }
    final sourceKind = r.read<String>('source_kind');
    final root = r.readNullable<String>('source_root');
    if (status != TrackStatus.remote ||
        sourceKind != SourceKind.plugin ||
        root == null) {
      return const _SeedNotOnline();
    }
    if ((await pluginsClosedToAi(readDb())).contains(root)) {
      return const _SeedNotFound();
    }
    final account = r.readNullable<String>('source_account');
    final live = await readPluginRows().liveById(root);
    if (live == null ||
        live.kind != PluginKind.streaming.wire ||
        pluginSourceAccount(live) != account) {
      return const _SeedNotFound();
    }
    return _SeedFound(
      installId: root,
      itemId: r.read<String>('locator'),
      title: r.readNullable<String>('title'),
    );
  }
}
