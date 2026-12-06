import 'package:material_ui/material_ui.dart';

import 'live_demo_chat_dates.dart';
import 'live_demo_chat_store.dart';
import 'live_demo_message_history.dart';

class LiveDemoChatSearch extends StatefulWidget {
  const LiveDemoChatSearch({super.key, required this.search});

  final Future<List<LiveDemoMessage>> Function(String term, bool Function() current) search;

  @override
  State<LiveDemoChatSearch> createState() => _LiveDemoChatSearchState();
}

class _LiveDemoChatSearchState extends State<LiveDemoChatSearch> {
  final _term = TextEditingController();
  Future<List<LiveDemoMessage>>? _results;
  int _revision = 0;

  void _search() {
    final term = chatSearchText(_term.text);
    final revision = ++_revision;
    final results = term.isEmpty
        ? null
        : widget.search(term, () => mounted && revision == _revision);
    setState(() {
      _results = results;
    });
  }

  @override
  void dispose() {
    _revision++;
    _term.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: const Color(0xFF211633),
        title: const Text('Sohbette ara'),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: TextField(
              controller: _term,
              autofocus: true,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => _search(),
              decoration: InputDecoration(
                labelText: 'Mesaj ara',
                suffixIcon: IconButton(
                  tooltip: 'Ara',
                  onPressed: _search,
                  icon: const Icon(Icons.search),
                ),
              ),
            ),
          ),
          Expanded(
            child: FutureBuilder<List<LiveDemoMessage>>(
              future: _results,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.none) {
                  return const Center(child: Text('Aranacak metni girin.'));
                }
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (snapshot.hasError) {
                  return LiveDemoChatRetry(
                    message: 'Arama tamamlanamadı. Yerel bağlantınızı kontrol edin.',
                    retry: _search,
                  );
                }
                final messages = snapshot.data ?? [];
                if (messages.isEmpty) {
                  return const Center(child: Text('Eşleşen mesaj bulunamadı.'));
                }
                final now = DateTime.now();
                return ListView.builder(
                  itemCount: messages.length,
                  itemBuilder: (context, index) {
                    final message = messages[index];
                    final date = message.createdAt?.toDate();
                    return ListTile(
                      title: Text(message.text),
                      subtitle: date == null
                          ? null
                          : Text('${chatDayLabel(date, now)} · ${chatMessageTime(date)}'),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
