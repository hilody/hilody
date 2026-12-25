import 'package:analysis_server_plugin/plugin.dart';
import 'package:analysis_server_plugin/registry.dart';

import 'src/directive_rule.dart';
import 'src/layout_rule.dart';

/// Entry point the analysis server loads (`plugins:` in analysis_options.yaml).
final plugin = HilodyArchitecturePlugin();

class HilodyArchitecturePlugin extends Plugin {
  @override
  String get name => 'hilody_architecture';

  @override
  void register(PluginRegistry registry) {
    // Warning rules are enabled by default; their code severity is ERROR.
    for (final rule in [
      DirectiveRule('module_dependency', 'Import crosses the module DAG.'),
      DirectiveRule('domain_no_flutter', 'domain/ imports Flutter.'),
      DirectiveRule('domain_layer', 'domain/ imports data/, state/ or ui/.'),
      DirectiveRule('state_no_ui', 'state/ imports ui/.'),
      DirectiveRule('package_imports_app', 'A package imports the app.'),
      DirectiveRule('source_api_door', 'Closed door of hilody_source_api.'),
      DirectiveRule('screens_no_data', 'screens/ imports data/ or database/.'),
      DirectiveRule('rust_only_from_data', 'rust/ imported outside data/.'),
      LayoutApiRule(),
    ]) {
      registry.registerWarningRule(rule);
    }
  }
}
