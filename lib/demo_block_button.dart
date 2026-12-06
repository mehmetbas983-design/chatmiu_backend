import 'package:firebase_core/firebase_core.dart';
import 'package:material_ui/material_ui.dart';

import 'demo_block_list.dart';

class DemoBlockButton extends StatefulWidget {
  const DemoBlockButton({
    super.key,
    required this.blockList,
    required this.contact,
    required this.blocked,
  });

  final DemoBlockList blockList;
  final DemoContact contact;
  final bool blocked;

  @override
  State<DemoBlockButton> createState() => _DemoBlockButtonState();
}

class _DemoBlockButtonState extends State<DemoBlockButton> {
  bool _saving = false;

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await widget.blockList.setBlocked(widget.contact, blocked: widget.blocked);
    } on FirebaseException {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Engelleme tercihi kaydedilemedi.')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return OutlinedButton(
      onPressed: _saving ? null : _save,
      child: Text(widget.blocked ? 'Engelle' : 'Engeli Kaldır'),
    );
  }
}
