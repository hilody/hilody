import 'package:hilody/src/extension/state/extension_registry.dart';
import 'package:hilody/src/online/online_extension.dart';
import 'package:hilody/src/online/ui/cloud/cloud_kinds.dart';

/// The sources the app itself registers, as the cloud pages take them.
final testCloudRegistry = ExtensionRegistry()
  ..install(const [OnlineExtension()]);
final subsonicKind = cloudKindOf(testCloudRegistry, 'subsonic')!;
final webdavKind = cloudKindOf(testCloudRegistry, 'webdav')!;
