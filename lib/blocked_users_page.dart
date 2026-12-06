import 'package:firebase_core/firebase_core.dart';
import 'package:material_ui/material_ui.dart';

import 'chatmiu_environment.dart';
import 'chatmiu_theme.dart';
import 'demo_block_button.dart';
import 'demo_block_list.dart';
import 'live_demo_chat_store.dart';

class BlockedUsersPage extends StatefulWidget {
  const BlockedUsersPage({super.key, this.blockList});

  final DemoBlockList? blockList;

  @override
  State<BlockedUsersPage> createState() => _BlockedUsersPageState();
}

class _BlockedUsersPageState extends State<BlockedUsersPage> {
  late final _blockList = widget.blockList ?? DemoBlockList.forCurrentAccount();
  late final _contacts = ChatmiuEnvironment.cloud && widget.blockList == null
      ? Stream<Set<DemoContact>>.value(const {})
      : _blockList?.watch();
  late final _live = widget.blockList == null
      ? LiveDemoChatStore.forCurrentAccount()
      : null;
  late final _liveAccess = _live?.watchAccess();
  late final _liveBlocks = _live?.blocks();
  final _unblocking = <String>{};

  Future<void> _unblock(String peer) async {
    if (!_unblocking.add(peer)) return;
    setState(() {});
    try {
      await _live!.unblock(peer);
    } on FirebaseException {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Engel kaldırılamadı.')),
        );
      }
    } finally {
      _unblocking.remove(peer);
      if (mounted) setState(() {});
    }
  }
  @override
  Widget build(BuildContext context) {
    final contacts = _contacts;
    return Scaffold(
      backgroundColor: ChatmiuTheme.background,
      appBar: AppBar(
        title: const Text('Engellenen Kullanıcılar'),
        backgroundColor: ChatmiuTheme.background,
        foregroundColor: ChatmiuTheme.text,
      ),
      body: contacts == null
          ? const Center(child: Text('Engellenen kullanıcı bulunmuyor.', style: TextStyle(color: ChatmiuTheme.muted)))
          : StreamBuilder<Set<DemoContact>>(
              stream: contacts,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return const Center(
                    child: Text('Engellenen kullanıcılar yüklenemedi.', style: TextStyle(color: ChatmiuTheme.muted)),
                  );
                }
                final blocked = snapshot.data;
                if (blocked == null) {
                  return const Center(child: CircularProgressIndicator());
                }
                final access = _liveAccess;
                if (access == null) return _blockedList(blocked, const []);
                return StreamBuilder<bool>(
                  stream: access,
                  builder: (context, accessSnapshot) {
                    if (accessSnapshot.data != true || accessSnapshot.hasError) {
                      return _blockedList(blocked, const []);
                    }
                    return StreamBuilder<List<ChatDocument>>(
                      stream: _liveBlocks,
                      builder: (context, snapshot) {
                        if (snapshot.hasError) {
                          return const Center(
                            child: Text('Engellenen kullanıcılar yüklenemedi.', style: TextStyle(color: ChatmiuTheme.muted)),
                          );
                        }
                        final live = snapshot.data;
                        if (live == null) {
                          return const Center(child: CircularProgressIndicator());
                        }
                        return _blockedList(blocked, live);
                      },
                    );
                  },
                );
              },
            ),
    );
  }

  Widget _blockedList(Set<DemoContact> demo, List<ChatDocument> live) {
    if (demo.isEmpty && live.isEmpty) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.block, size: 70, color: ChatmiuTheme.accent),
            SizedBox(height: 16),
            Text(
              'Engellenen kullanıcı bulunmuyor.',
              style: TextStyle(color: ChatmiuTheme.muted),
            ),
          ],
        ),
      );
    }
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        for (final contact in demo)
          ListTile(
            title: Text(contact.label, style: const TextStyle(color: ChatmiuTheme.text)),
            trailing: DemoBlockButton(
              key: ValueKey(contact),
              blockList: _blockList!,
              contact: contact,
              blocked: false,
            ),
          ),
        for (final contact in live)
          ListTile(
            key: ValueKey(contact.id),
            title: Text(contact.data()['label'] as String, style: const TextStyle(color: ChatmiuTheme.text)),
            trailing: OutlinedButton(
              onPressed: _unblocking.contains(contact.id)
                  ? null
                  : () => _unblock(contact.id),
              child: const Text('Engeli Kaldır'),
            ),
          ),
      ],
    );
  }
}
