import 'package:material_ui/material_ui.dart';

import 'demo_block_button.dart';
import 'demo_block_list.dart';
import 'demo_report_button.dart';
import 'demo_report_store.dart';

class DemoContactProfilePage extends StatefulWidget {
  const DemoContactProfilePage({
    super.key,
    required this.contact,
    required this.blockList,
    this.reportStore,
  });

  final DemoContact contact;
  final DemoBlockList? blockList;
  final DemoReportStore? reportStore;

  @override
  State<DemoContactProfilePage> createState() => _DemoContactProfilePageState();
}

class _DemoContactProfilePageState extends State<DemoContactProfilePage> {
  late final _contacts = widget.blockList?.watch();

  @override
  Widget build(BuildContext context) {
    final blockList = widget.blockList;
    return Scaffold(
      backgroundColor: const Color(0xFF160D25),
      appBar: AppBar(
        backgroundColor: const Color(0xFF241438),
        title: Text(widget.contact.label),
      ),
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircleAvatar(
              radius: 32,
              backgroundColor: const Color(0xFF7045A5),
              child: Text(widget.contact.label[0]),
            ),
            const SizedBox(height: 16),
            const Text('Örnek profil'),
            const SizedBox(height: 16),
            DemoReportButton(
              contact: widget.contact,
              reportStore: widget.reportStore,
            ),
            if (blockList != null) ...[
              const SizedBox(height: 16),
              StreamBuilder<Set<DemoContact>>(
                stream: _contacts,
                builder: (context, snapshot) {
                  if (snapshot.hasError) {
                    return const Text('Engelleme durumu kontrol edilemedi.');
                  }
                  final blocked = snapshot.data;
                  if (blocked == null) return const CircularProgressIndicator();
                  if (blocked.contains(widget.contact)) {
                    return const Text('Engellendi');
                  }
                  return DemoBlockButton(
                    blockList: blockList,
                    contact: widget.contact,
                    blocked: true,
                  );
                },
              ),
            ],
          ],
        ),
      ),
    );
  }
}
