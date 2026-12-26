import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody/hilody.dart';
import 'package:hilody_source_api/hilody_source_api.dart' show SourceError;
import 'package:material_ui/material_ui.dart';

/// The account page an extension writes for its own source, as small as it
/// gets: a code, a save button, the error kind and a delete button.
class FakeAccountPage extends ConsumerStatefulWidget {
  const FakeAccountPage({super.key, required this.kind, this.uid});
  final String kind;
  final String? uid;

  @override
  ConsumerState<FakeAccountPage> createState() => _FakeAccountPageState();
}

class _FakeAccountPageState extends ConsumerState<FakeAccountPage> {
  final _code = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final repo = checkingRepository(
      ref.read(cloudAccountRepositoryProvider),
      CancelToken(),
    );
    try {
      if (widget.uid case final uid?) {
        await repo.edit(uid, password: _code.text);
      } else {
        await repo.add(widget.kind, '', null, _code.text, 'Home');
      }
      if (mounted) await Navigator.of(context).maybePop();
    } on SourceError catch (error) {
      if (mounted) setState(() => _error = error.kind.name);
    }
  }

  @override
  Widget build(BuildContext context) {
    final account = ref
        .watch(cloudAccountsProvider)
        .value
        ?.where((a) => a.uid == widget.uid)
        .firstOrNull;
    return CloudAccountPage(
      title: 'Fake account',
      children: [
        TextField(key: const ValueKey('fake-code'), controller: _code),
        TextButton(onPressed: _save, child: const Text('Save fake')),
        if (_error case final error?) Text(error),
        if (account != null)
          TextButton(
            onPressed: () => deleteAccount(context, ref, account),
            child: const Text('Delete fake'),
          ),
      ],
    );
  }
}
