import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../../l10n/gen/app_localizations.dart';
import '../../../../../library/domain/cloud/browse/browse_result.dart';
import '../../../../../library/state/cloud/browse/cloud_browse_providers.dart';
import '../../../../../library/state/cloud/cloud_account_prefs_provider.dart';
import '../../../../../library/state/cloud/cloud_account_states_impl.dart';
import '../../../../../library/ui/detail/detail_header.dart';
import '../../../../../library/ui/detail/detail_tint.dart';
import '../../../detail/detail_states.dart';
import '../../../search/online_locations.dart';
import '../../../source/refresh_keys.dart';
import '../../../states/gone_view.dart';
import '../../cloud_kinds.dart';
import '../../cloud_routes.dart';
import '../../page/cloud_page_states.dart';
import '../cloud_cover.dart';

/// Resolves the live [CloudAccountView] matching [uid] and [kind], or null if
/// removed.
CloudAccountView? resolveCloudAccount(
  WidgetRef ref,
  String uid, {
  CloudKind? kind,
}) {
  final accounts = ref.watch(cloudAccountsProvider).value;
  if (accounts == null) return null;
  for (final account in accounts) {
    if (account.uid == uid && (kind == null || account.kind == kind.name)) {
      return account;
    }
  }
  return null;
}

/// Ensures a detail route's URL [accountUid] is active before mounting its
/// detail controller and covers.
///
/// Never reads or renders another account's detail data. When [accountUid]
/// still exists and differs from the currently viewed account of [kind],
/// switches the viewed account to [accountUid] once the route is current. When
/// [accountUid] no longer exists, renders a non-actionable gone view.
class CloudDetailAccountGate extends ConsumerStatefulWidget {
  const CloudDetailAccountGate({
    super.key,
    required this.kind,
    required this.accountUid,
    required this.nameHint,
    required this.kindLabel,
    required this.circle,
    required this.numbered,
    required this.builder,
  });

  final CloudKind kind;
  final String accountUid;
  final String? nameHint;
  final String kindLabel;
  final bool circle;
  final bool numbered;
  final Widget Function(BuildContext context, CloudAccountView account) builder;

  @override
  ConsumerState<CloudDetailAccountGate> createState() =>
      _CloudDetailAccountGateState();
}

class _CloudDetailAccountGateState
    extends ConsumerState<CloudDetailAccountGate> {
  bool _selectDispatched = false;
  bool _wasCurrent = false;

  @override
  void didUpdateWidget(CloudDetailAccountGate oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.accountUid != widget.accountUid ||
        oldWidget.kind != widget.kind) {
      _selectDispatched = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final kind = widget.kind;
    ref.listen<String?>(viewedCloudAccountUidProvider(kind.name), (_, _) {
      _selectDispatched = false;
    });

    final isCurrent = ModalRoute.of(context)?.isCurrent ?? true;
    if (isCurrent && !_wasCurrent) {
      _selectDispatched = false;
    }
    _wasCurrent = isCurrent;

    final accountsAsync = ref.watch(cloudAccountsProvider);
    if (accountsAsync.isLoading && !accountsAsync.hasValue) {
      return DetailFrame(
        tint: const DetailTint(loading: true),
        shellActions: false,
        title: widget.nameHint ?? '',
        titleInContent: false,
        fallback: OnlineLocations.root,
        child: DetailSkeleton(circle: widget.circle, numbered: widget.numbered),
      );
    }

    CloudAccountView? account;
    for (final item in accountsAsync.value ?? const <CloudAccountView>[]) {
      if (item.uid == widget.accountUid && item.kind == kind.name) {
        account = item;
        break;
      }
    }
    if (account == null) {
      return DetailFrame(
        tint: DetailTint.none,
        shellActions: false,
        title: widget.nameHint ?? '',
        titleInContent: false,
        fallback: OnlineLocations.root,
        child: KEmpty(
          announce: true,
          aboveDock: true,
          icon: KIcons.serverUnreachable,
          title: l10n.onlineDetailGone(
            widget.nameHint ?? widget.kindLabel,
            kind.shortTitle(context),
          ),
        ),
      );
    }

    final viewedUid = ref.watch(viewedCloudAccountUidProvider(kind.name));
    if (viewedUid != widget.accountUid) {
      if (isCurrent && !_selectDispatched) {
        _selectDispatched = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          if (ref.read(viewedCloudAccountUidProvider(kind.name)) !=
              widget.accountUid) {
            unawaited(
              ref
                  .read(cloudAccountPrefsProvider.notifier)
                  .select(kind.name, widget.accountUid),
            );
          }
        });
      }
      return DetailFrame(
        tint: const DetailTint(loading: true),
        shellActions: false,
        title: widget.nameHint ?? '',
        titleInContent: false,
        fallback: OnlineLocations.root,
        child: DetailSkeleton(circle: widget.circle, numbered: widget.numbered),
      );
    }

    return widget.builder(context, account);
  }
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
    this.onLine2Tap,
    this.line2AvatarSeed,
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
  final VoidCallback? onLine2Tap;
  final String? line2AvatarSeed;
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
    final KDetailLine? line2Widget;
    if (sub == null || sub.isEmpty) {
      line2Widget = null;
    } else if (onLine2Tap != null) {
      line2Widget = KDetailLine(
        text: sub,
        leading: line2AvatarSeed == null
            ? null
            : KCover(
                image: null,
                size: 20,
                placeholderSeed: line2AvatarSeed!,
                circle: true,
              ),
        onTap: onLine2Tap,
      );
    } else {
      line2Widget = KDetailLine(text: sub);
    }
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
      line2: line2Widget,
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
class CloudDetailShell<T> extends StatefulWidget {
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
    required this.accountUidOf,
    required this.isEmpty,
    required this.titleOf,
    required this.onRefresh,
    required this.builder,
    this.tintOf,
    this.titleInContent = true,
  });

  final CloudKind kind;
  final String accountUid;
  final String accountName;
  final String? nameHint;
  final String kindLabel;
  final bool circle;
  final bool numbered;
  final AsyncValue<BrowseResult<T>?> asyncResult;
  final String Function(T value) accountUidOf;
  final bool Function(T value) isEmpty;
  final String Function(T value) titleOf;
  final Future<void> Function() onRefresh;
  final Widget Function(BuildContext context, T value) builder;
  final DetailTint Function(T value)? tintOf;
  final bool titleInContent;

  @override
  State<CloudDetailShell<T>> createState() => _CloudDetailShellState<T>();
}

class _CloudDetailShellState<T> extends State<CloudDetailShell<T>> {
  T? _lastLoaded;

  @override
  void initState() {
    super.initState();
    _syncLastLoaded();
  }

  @override
  void didUpdateWidget(CloudDetailShell<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.accountUid != widget.accountUid) {
      _lastLoaded = null;
    }
    _syncLastLoaded();
  }

  void _syncLastLoaded() {
    final raw = widget.asyncResult.value;
    if (raw is BrowseItems<T>) {
      _lastLoaded = widget.accountUidOf(raw.value) == widget.accountUid
          ? raw.value
          : null;
    } else if (!widget.asyncResult.isLoading &&
        !(raw is BrowseFailure<T> &&
            raw.error.kind == SourceErrorKind.rateLimited)) {
      _lastLoaded = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final rawResult = widget.asyncResult.value;
    final rawLoaded = rawResult is BrowseItems<T> ? rawResult.value : null;
    final staleAccount =
        rawLoaded != null &&
        widget.accountUidOf(rawLoaded) != widget.accountUid;
    final result = staleAccount ? null : rawResult;
    final loaded = staleAccount ? null : rawLoaded;
    final busyFailure =
        result is BrowseFailure<T> &&
            result.error.kind == SourceErrorKind.rateLimited
        ? result.error
        : null;
    final keptLoaded = loaded ?? (busyFailure != null ? _lastLoaded : null);
    final empty = keptLoaded != null && widget.isEmpty(keptLoaded);
    final displayTitle = keptLoaded != null
        ? widget.titleOf(keptLoaded)
        : (widget.nameHint ?? '');
    void retry() => unawaited(widget.onRefresh());

    final DetailTint tint;
    if (staleAccount || (widget.asyncResult.isLoading && keptLoaded == null)) {
      tint = const DetailTint(loading: true);
    } else if (keptLoaded != null && !empty && widget.tintOf != null) {
      tint = widget.tintOf!(keptLoaded);
    } else {
      tint = DetailTint.none;
    }

    final emptyBusy =
        !staleAccount &&
        !widget.asyncResult.isLoading &&
        keptLoaded == null &&
        busyFailure != null;

    Widget body;
    if (staleAccount || (widget.asyncResult.isLoading && keptLoaded == null)) {
      body = DetailSkeleton(circle: widget.circle, numbered: widget.numbered);
    } else if (widget.asyncResult.hasError && keptLoaded == null) {
      body = CloudUnreachableView(
        kind: widget.kind,
        accountName: widget.accountName,
        onRetry: retry,
      );
    } else if (busyFailure != null && keptLoaded != null) {
      final content = widget.isEmpty(keptLoaded)
          ? const DetailEmptyView()
          : RefreshIndicator(
              onRefresh: widget.onRefresh,
              child: ScrollConfiguration(
                behavior: ScrollConfiguration.of(context)
                    .copyWith(physics: const AlwaysScrollableScrollPhysics()),
                child: widget.builder(context, keptLoaded),
              ),
            );
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CloudServerBusyNotice(
            kind: widget.kind,
            accountName: widget.accountName,
          ),
          Expanded(child: content),
        ],
      );
    } else if (result == null) {
      body = GoneView(
        title: l10n.onlineDetailGone(
          widget.nameHint ?? widget.kindLabel,
          widget.accountName,
        ),
        onRetry: retry,
      );
    } else {
      body = switch (result) {
        BrowseOffline() => CloudOfflineView(onRetry: retry),
        BrowseFailure(:final error)
            when error.kind == SourceErrorKind.authFailed =>
          CloudNeedsLoginView(
            kind: widget.kind,
            accountName: widget.accountName,
            onSignIn: () => openCloudAccountPage(
              context,
              widget.kind.name,
              widget.accountUid,
            ),
          ),
        BrowseFailure(:final error)
            when error.kind == SourceErrorKind.rateLimited =>
          RefreshKeys(
            onRefresh: retry,
            child: CloudServerBusyView(
              kind: widget.kind,
              accountName: widget.accountName,
              onRefresh: widget.onRefresh,
            ),
          ),
        BrowseFailure(:final error)
            when error.kind == SourceErrorKind.notFound =>
          GoneView(
            title: l10n.onlineDetailGone(
              widget.nameHint ?? widget.kindLabel,
              widget.accountName,
            ),
            onRetry: retry,
          ),
        BrowseFailure() => CloudUnreachableView(
          kind: widget.kind,
          accountName: widget.accountName,
          onRetry: retry,
        ),
        BrowseItems(:final value) when widget.isEmpty(value) =>
          const DetailEmptyView(),
        BrowseItems(:final value) => RefreshIndicator(
          onRefresh: widget.onRefresh,
          child: ScrollConfiguration(
            behavior: ScrollConfiguration.of(context)
                .copyWith(physics: const AlwaysScrollableScrollPhysics()),
            child: widget.builder(context, value),
          ),
        ),
      };
    }

    return CloudBusyAutoReloader(
      busy: emptyBusy,
      hasContent: keptLoaded != null,
      retryAfter: busyFailure?.retryAfter,
      scopeKey: widget.accountUid,
      onReload: retry,
      child: DetailFrame(
        tint: tint,
        shellActions: false,
        title: displayTitle,
        titleInContent: widget.titleInContent && keptLoaded != null && !empty,
        fallback: OnlineLocations.root,
        child: body,
      ),
    );
  }
}
