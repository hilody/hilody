import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody_ui/hilody_ui.dart';

import '../../../library/state/cloud/cloud_account_states_impl.dart';
import 'accounts/account_form_page.dart';
import 'accounts/account_list_page.dart';
import 'cloud_folder_picker_page.dart';
import 'cloud_kinds.dart';

List<RouteBase> cloudRoutes() {
  CloudKind kind(GoRouterState s) =>
      CloudKind.values.asNameMap()[s.pathParameters['kind']] ??
      CloudKind.subsonic;
  GoRoute route(String suffix, Widget Function(GoRouterState) build) => GoRoute(
    path: 'cloud/:kind/accounts$suffix',
    redirect: (_, s) =>
        CloudKind.values.any((k) => k.name == s.pathParameters['kind'])
        ? null
        : '/online',
    pageBuilder: (_, s) => KDetailPage(key: s.pageKey, child: build(s)),
  );
  return [
    route('', (s) => CloudAccountListPage(kind: kind(s))),
    route(
      '/add',
      (s) => CloudAccountFormPage(
        kind: kind(s),
        prefill: s.extra is AccountPrefill ? s.extra as AccountPrefill : null,
      ),
    ),
    route(
      '/:uid/folder',
      (s) => CloudFolderPickerPage(
        uid: s.pathParameters['uid']!,
        afterAdd: s.extra == true,
      ),
    ),
    route(
      '/:uid',
      (s) => CloudAccountFormPage(kind: kind(s), uid: s.pathParameters['uid']!),
    ),
  ];
}

String cloudAccountPath(String kind, String uid) =>
    '/online/cloud/$kind/accounts/${Uri.encodeComponent(uid)}';

void openCloudAccountPage(BuildContext context, String kind, String uid) =>
    context.push(cloudAccountPath(kind, uid));

Future<void> openCloudAccountReAdd(
  BuildContext context,
  String sourceUid,
) async {
  final repo = ProviderScope.containerOf(
    context,
    listen: false,
  ).read(cloudAccountRepositoryProvider);
  final prefill = await repo.reAddPrefill(sourceUid);
  if (prefill == null || !context.mounted) return;
  context.push('/online/cloud/${prefill.kind}/accounts/add', extra: prefill);
}
