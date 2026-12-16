import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody_ui/hilody_ui.dart';

import '../../online/ui/cloud/accounts/account_form_page.dart';
import '../../online/ui/cloud/cloud_folder_picker_page.dart';

import '../../extension/state/extension_registry.dart';
import 'state/first_run_gate.dart';
import 'ui/first_run_page.dart';

/// The first-run route, top level (outside the shell), served at
/// [firstRunPath]. The router redirects here while setup is not done.
void registerFirstRun(ExtensionRegistry registry) {
  registry.addRoute(
    // Setup redirects every other location back here. Push details under
    // the same path so the shell is never created behind the form.
    GoRoute(
      path: firstRunPath,
      pageBuilder: (_, state) {
        final extra = state.extra;
        if (extra is CloudAccountFormPage || extra is CloudFolderPickerPage) {
          return KDetailPage(key: state.pageKey, child: extra as Widget);
        }
        return MaterialPage<void>(
          key: state.pageKey,
          child: const FirstRunPage(),
        );
      },
    ),
  );
}
