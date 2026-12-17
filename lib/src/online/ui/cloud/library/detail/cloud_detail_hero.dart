import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../../l10n/gen/app_localizations.dart';
import '../../../../../library/domain/cloud/browse/browse_result.dart';
import '../../../../../library/state/cloud/cloud_account_states_impl.dart';
import '../../../../../library/ui/detail/detail_header.dart';
import '../../../detail/detail_states.dart';
import '../../../search/online_locations.dart';
import '../../../states/gone_view.dart';
import '../../cloud_kinds.dart';
import '../../cloud_routes.dart';
import '../../page/cloud_page_states.dart';
import '../cloud_cover.dart';

/// Resolves the live [CloudAccountView] matching [uid], or null if removed.
CloudAccountView? resolveCloudAccount(WidgetRef ref, String uid) {
  final accounts = ref.watch(cloudAccountsProvider).value;
  if (accounts == null) return null;
  for (final account in accounts) {
    if (account.uid == uid) return account;
  }
  return null;
}

/// Hero block at the top of a cloud album, artist, or playlist detail page.
class CloudDetailHero extends StatelessWidget {
  const CloudDetailHero({
    super.key,
    required this.kind,
    required this.accountUid,
    required this.placeholderSeed,
    required this.title,
    required this.line3,
    this.coverRef,
    this.circle = false,
    this.placeholderIcon,
    this.line2,
    this.actions,
    this.albumTitle,
    this.albumArtist,
    this.trackLocators = const [],
  });

  final CloudKind kind;
  final String accountUid;
  final String? coverRef;
  final String placeholderSeed;
  final String title;
  final String? line2;
  final String line3;
  final bool circle;
  final IconData? placeholderIcon;
  final Widget? actions;
  final String? albumTitle;
  final String? albumArtist;
  final List<String> trackLocators;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final sub = line2?.trim();
    return KDetailHero(
      circle: circle,
      coverBuilder: (_, side, radius) => CloudCover(
        kind: kind,
        accountUid: accountUid,
        coverRef: coverRef,
        placeholderSeed: placeholderSeed,
        dimension: side,
        radius: radius,
        circle: circle,
        placeholderIcon: placeholderIcon,
        albumTitle: albumTitle,
        albumArtist: albumArtist,
        trackLocators: trackLocators,
      ),
      title: title,
      line2: sub == null || sub.isEmpty ? null : KDetailLine(text: sub),
      line3: line3,
      line3Leading: Icon(
        kind.icon,
        size: KDetailHero.line3LeadingSize,
        color: scheme.onSurfaceVariant,
      ),
      actions: actions ?? const SizedBox.shrink(),
    );
  }
}

/// Shared frame and state switching for cloud album, artist, and playlist
/// detail pages.
class CloudDetailShell<T> extends StatelessWidget {
  const CloudDetailShell({
    super.key,
    required this.kind,
    required this.accountUid,
    required this.accountName,
    required this.nameHint,
    required this.kindLabel,
    required this.circle,
    required this.numbered,
    required this.asyncResult,
    required this.isEmpty,
    required this.titleOf,
    required this.onRefresh,
    required this.builder,
  });

  final CloudKind kind;
  final String accountUid;
  final String accountName;
  final String? nameHint;
  final String kindLabel;
  final bool circle;
  final bool numbered;
  final AsyncValue<BrowseResult<T>?> asyncResult;
  final bool Function(T value) isEmpty;
  final String Function(T value) titleOf;
  final Future<void> Function() onRefresh;
  final Widget Function(BuildContext context, T value) builder;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final result = asyncResult.value;
    final loaded = result is BrowseItems<T> ? result.value : null;
    final empty = loaded != null && isEmpty(loaded);
    final displayTitle = loaded != null ? titleOf(loaded) : (nameHint ?? '');
    void retry() => unawaited(onRefresh());

    Widget body;
    if (asyncResult.isLoading && loaded == null) {
      body = DetailSkeleton(circle: circle, numbered: numbered);
    } else if (asyncResult.hasError && loaded == null) {
      body = CloudUnreachableView(accountName: accountName, onRetry: retry);
    } else if (result == null) {
      body = GoneView(
        title: l10n.onlineDetailGone(nameHint ?? kindLabel, accountName),
        onRetry: retry,
      );
    } else {
      body = switch (result) {
        BrowseOffline() => CloudOfflineView(onRetry: retry),
        BrowseFailure(:final error)
            when error.kind == SourceErrorKind.authFailed =>
          CloudNeedsLoginView(
            accountName: accountName,
            onSignIn: () =>
                openCloudAccountPage(context, kind.name, accountUid),
          ),
        BrowseFailure(:final error)
            when error.kind == SourceErrorKind.notFound =>
          GoneView(
            title: l10n.onlineDetailGone(nameHint ?? kindLabel, accountName),
            onRetry: retry,
          ),
        BrowseFailure() => CloudUnreachableView(
          accountName: accountName,
          onRetry: retry,
        ),
        BrowseItems(:final value) when isEmpty(value) =>
          const DetailEmptyView(),
        BrowseItems(:final value) => RefreshIndicator(
          onRefresh: onRefresh,
          child: ScrollConfiguration(
            behavior: ScrollConfiguration.of(context)
                .copyWith(physics: const AlwaysScrollableScrollPhysics()),
            child: builder(context, value),
          ),
        ),
      };
    }

    return DetailFrame(
      shellActions: false,
      title: displayTitle,
      titleInContent: loaded != null && !empty,
      fallback: OnlineLocations.root,
      child: body,
    );
  }
}
