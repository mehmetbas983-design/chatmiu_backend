import 'package:material_ui/material_ui.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'chatmiu_theme.dart';

const _gold = Color(0xFFFFD48A);
const _pink = Color(0xFFFFA4DE);
const _panel = Color(0xFF302735);

class ChatmiuRewardActions extends StatelessWidget {
  const ChatmiuRewardActions({super.key});

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      IconButton(
        tooltip: 'Günlük Ödül Takvimi',
        color: _gold,
        icon: const Icon(Icons.calendar_month_rounded),
        onPressed: () {
          final uid = FirebaseAuth.instance.currentUser?.uid;
          if (uid == null) return;
          showDialog<void>(context: context, builder: (_) => _Calendar(root: _root(uid)));
        },
      ),
      IconButton(
        tooltip: 'Görev ve Hediye Merkezi',
        color: _pink,
        icon: const ShaderMask(
          blendMode: BlendMode.srcIn,
          shaderCallback: _taskGradient,
          child: Icon(Icons.fact_check_outlined, color: Colors.white),
        ),
        onPressed: () {
          final uid = FirebaseAuth.instance.currentUser?.uid;
          if (uid == null) return;
          Navigator.of(context).push<void>(MaterialPageRoute(
            builder: (_) => _TaskCenter(root: _root(uid)),
          ));
        },
      ),
    ],
  );
}

DocumentReference<Map<String, dynamic>> _root(String uid) =>
    FirebaseFirestore.instance.collection('chatmiuDecorations').doc(uid);

String _rewardError(FirebaseException error) => error.code == 'permission-denied'
    ? 'Ödül şu anda alınamıyor. Günlük ödülü daha önce aldıysan bir sonraki UTC gününde tekrar dene.'
    : 'Ödül kaydedilemedi. Bağlantını kontrol edip tekrar dene.';

Shader _taskGradient(Rect bounds) => const LinearGradient(
  colors: [Color(0xFFBA8DFF), _pink],
).createShader(bounds);

class _Calendar extends StatefulWidget {
  const _Calendar({required this.root});

  final DocumentReference<Map<String, dynamic>> root;

  @override
  State<_Calendar> createState() => _CalendarState();
}

class _CalendarState extends State<_Calendar> {
  late final _stream = widget.root.snapshots();
  bool _busy = false;
  String? _error;

  Future<void> _claim() async {
    setState(() { _busy = true; _error = null; });
    try {
      await widget.root.firestore.runTransaction((tx) async {
        final previous = (await tx.get(widget.root)).data()?['dailyCount'] as int? ?? 0;
        if (previous >= 7) return;
        tx.set(widget.root, {'dailyCount': previous + 1, 'claimedAt': FieldValue.serverTimestamp()});
      });
    } on FirebaseException catch (error) {
      if (mounted) setState(() => _error = _rewardError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
  static const _rewards = [
    'Mor çerçeve', 'Ay rozeti', 'Yıldız süsü',
    'Pembe çerçeve', 'Işık rozeti', 'Altın süs',
  ];

  @override
  Widget build(BuildContext context) => StreamBuilder(
    stream: _stream,
    builder: (context, snapshot) {
      final count = snapshot.data?.data()?['dailyCount'] as int? ?? 0;
      return Dialog(
      backgroundColor: ChatmiuTheme.background,
      insetPadding: const EdgeInsets.all(16),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(28),
        side: const BorderSide(color: Color(0xFF684970)),
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Expanded(child: Text('Günlük Ödül Takvimi',
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold))),
                IconButton(
                  tooltip: 'Kapat',
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            const Text('Kaçırılan günler kazanımları silmez. Günler UTC’ye göre yenilenir.'),
            const SizedBox(height: 16),
            GridView.count(
              crossAxisCount: 3,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisExtent: 108,
              crossAxisSpacing: 8,
              mainAxisSpacing: 8,
              children: [
                for (var index = 0; index < _rewards.length; index++)
                  _RewardTile(
                    day: index + 1,
                    name: _rewards[index],
                    claimed: index < count,
                  ),
              ],
            ),
            const SizedBox(height: 10),
            _panelBox(
              featured: true,
              child: ListTile(
                leading: Icon(count >= 7 ? Icons.check_circle_outline : Icons.redeem_rounded, color: _gold, size: 36),
                title: Text('7. Gün · Altın Aurora'),
                subtitle: Text('Özel dekoratif profil hediyesi'),
              ),
            ),
            const SizedBox(height: 16),
            if (snapshot.hasError) const Text('Ödül kayıtlarına erişilemiyor.'),
            if (_error case final error?) Text(error),
            _ClaimButton(
              label: _busy ? 'Kaydediliyor…' : count >= 7 ? 'Takvim tamamlandı' : 'Ödülümü Al',
              onPressed: _busy || !snapshot.hasData || snapshot.hasError || count >= 7 ? null : _claim,
            ),
          ],
        ),
      ),
      );
    },
  );
}

class _RewardTile extends StatelessWidget {
  const _RewardTile({required this.day, required this.name, required this.claimed});

  final int day;
  final String name;
  final bool claimed;

  @override
  Widget build(BuildContext context) => _panelBox(
    featured: claimed,
    child: Padding(
      padding: const EdgeInsets.all(4),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text('Gün $day'),
          const SizedBox(height: 5),
          Icon(claimed ? Icons.check_circle_outline : Icons.card_giftcard,
            color: claimed ? _pink : _gold, semanticLabel: claimed ? 'Alındı' : null),
          const SizedBox(height: 4),
          Text(name, textAlign: TextAlign.center, maxLines: 2,
            style: const TextStyle(fontSize: 12)),
        ],
      ),
    ),
  );
}

class _TaskCenter extends StatefulWidget {
  const _TaskCenter({required this.root});

  final DocumentReference<Map<String, dynamic>> root;

  @override
  State<_TaskCenter> createState() => _TaskCenterState();
}

class _TaskCenterState extends State<_TaskCenter> {
  late final _stream = widget.root.collection('tasks').snapshots();
  Set<String> _claimed = {};
  late final _profileStream = widget.root.firestore.collection('users').doc(widget.root.id).snapshots();
  final _acknowledged = <String>{};
  final _busy = <String>{};

  Future<void> _claimTask(String id) async {
    setState(() => _busy.add(id));
    try {
      await widget.root.collection('tasks').doc(id).set({'claimedAt': FieldValue.serverTimestamp()});
    } on FirebaseException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(_rewardError(error))),
        );
      }
    } finally {
      if (mounted) setState(() => _busy.remove(id));
    }
  }

  static const _tasks = [
    ('Gizlilik ayarlarını incele', 'Ay ışığı rozeti', 'privacy'),
    ('Topluluk kurallarını öğren', 'Altın yıldız süsü', 'guidelines'),
    ('Profilini özelleştir (isteğe bağlı)', 'Mor profil çerçevesi', 'profile'),
    ('İlgi alanlarını seç', 'Pembe profil süsü', 'interests'),
  ];

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Görev ve Hediye Merkezi')),
    body: StreamBuilder(
      stream: _stream,
      builder: (context, snapshot) {
        if (snapshot.hasError) return const Center(child: Text('Görev kayıtlarına erişilemiyor.'));
        if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
        _claimed = snapshot.data!.docs.map((doc) => doc.id).toSet();
        return StreamBuilder(
          stream: _profileStream,
          builder: (context, profile) {
            final bio = profile.data?.data()?['bio'];
            final customized = bio is String && bio.trim().isNotEmpty;
            return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        _panelBox(
          featured: true,
          child: const ListTile(
            leading: Icon(Icons.redeem_rounded, color: _gold, size: 38),
            title: Text('Başlangıç görevleri'),
            subtitle: Text('İsteğe bağlı · Dekoratif profil ödülleri'),
          ),
        ),
        for (var index = 0; index < _tasks.length; index++) ...[
          const SizedBox(height: 12),
          _task(index, customized),
        ],
      ],
            );
          },
        );
      },
    ),
  );

  Widget _task(int index, bool customized) {
    final (title, reward, id) = _tasks[index];
    final claimed = _claimed.contains(id);
    final completed = claimed || (id == 'profile' ? customized : _acknowledged.contains(id));
    return _panelBox(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(Icons.card_giftcard, color: _pink),
                const SizedBox(width: 12),
                Expanded(child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
                    Text(reward, style: const TextStyle(color: _gold)),
                  ],
                )),
                if (completed) const Icon(Icons.check_circle_outline, color: _gold),
              ],
            ),
            const SizedBox(height: 12),
            LinearProgressIndicator(
              value: completed ? 1 : 0,
              minHeight: 4,
              color: _pink,
              backgroundColor: const Color(0xFF524354),
              semanticsLabel: 'Görev ilerlemesi',
            ),
            const SizedBox(height: 8),
            Text(claimed ? 'Ödül alındı · 1/1' : completed ? 'Tamamlandı · 1/1' : 'Başlanmadı · 0/1'),
            if (!completed && id == 'profile')
              const Text('Profilini Düzenle ekranında biyografini kaydet.'),
            if (!completed && id != 'profile')
              TextButton(
                onPressed: () => setState(() => _acknowledged.add(id)),
                child: const Text('Tamamladığımı belirt'),
              ),
            if (completed && !claimed) ...[
              const SizedBox(height: 8),
              _ClaimButton(
                label: 'Ödülü Al',
                onPressed: _busy.contains(id) ? null : () => _claimTask(id),
              ),
            ],
          ],
        ),
      ),
    );
  }
}


class ProfileDecorations extends StatefulWidget {
  const ProfileDecorations({super.key, required this.uid});
  final String uid;

  @override
  State<ProfileDecorations> createState() => _ProfileDecorationsState();
}

class _ProfileDecorationsState extends State<ProfileDecorations> {
  late final _account = _root(widget.uid);
  late final _daily = _account.snapshots();
  late final _tasks = _account.collection('tasks').snapshots();
  late final _display = _account.collection('display').doc('profile');
  late final _selected = _display.snapshots();
  bool _saving = false;
  static const _dailyGifts = {
    'day1': 'Mor çerçeve',
    'day2': 'Ay rozeti',
    'day3': 'Yıldız süsü',
    'day4': 'Pembe çerçeve',
    'day5': 'Işık rozeti',
    'day6': 'Altın süs',
    'aurora': 'Altın Aurora',
  };
  static const _labels = {
    ..._dailyGifts,
    'privacy': 'Ay ışığı rozeti',
    'guidelines': 'Altın yıldız süsü',
    'profile': 'Mor profil çerçevesi',
    'interests': 'Pembe profil süsü',
  };

  Future<void> _save(String? gift) async {
    if (gift == null || _saving) return;
    setState(() => _saving = true);
    try {
      if (gift.isEmpty) {
        await _display.delete();
      } else {
        await _display.set({'gift': gift});
      }
    } on FirebaseException {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Profil süsü kaydedilemedi.')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => StreamBuilder(
    stream: _daily,
    builder: (context, daily) => StreamBuilder(
      stream: _tasks,
      builder: (context, tasks) {
        final count = daily.data?.data()?['dailyCount'];
        final owned = {
          if (count is int) ..._dailyGifts.keys.take(count.clamp(0, 7)),
          ...?tasks.data?.docs.map((doc) => doc.id).where(_labels.containsKey),
        };
        if (owned.isEmpty) return const SizedBox.shrink();
        return StreamBuilder(
          stream: _selected,
          builder: (context, selection) {
            final gift = selection.data?.data()?['gift'];
            final active = gift is String && owned.contains(gift) ? gift : '';
            return Column(
              children: [
                if (active.isNotEmpty)
                  Chip(
                    avatar: const Icon(Icons.auto_awesome, color: _gold),
                    label: Text(_labels[active]!),
                  ),
                DropdownButton<String>(
                  value: active,
                  onChanged: _saving || !selection.hasData ? null : _save,
                  items: [
                    const DropdownMenuItem(value: '', child: Text('Profil süsü seç')),
                    for (final id in owned)
                      DropdownMenuItem(value: id, child: Text(_labels[id]!)),
                  ],
                ),
              ],
            );
          },
        );
      },
    ),
  );
}

Widget _panelBox({required Widget child, bool featured = false}) => DecoratedBox(
  decoration: BoxDecoration(
    color: _panel,
    gradient: featured ? const LinearGradient(
      colors: [Color(0xFF502863), Color(0xFF382239)],
    ) : null,
    border: Border.all(color: featured ? const Color(0xFF9E509A) : ChatmiuTheme.outline),
    borderRadius: BorderRadius.circular(18),
  ),
  child: child,
);

class _ClaimButton extends StatelessWidget {
  const _ClaimButton({required this.label, required this.onPressed});

  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      gradient: onPressed == null ? null : ChatmiuTheme.actionGradient,
      borderRadius: BorderRadius.circular(16),
    ),
    child: FilledButton(
      onPressed: onPressed,
      style: onPressed == null ? null : FilledButton.styleFrom(backgroundColor: Colors.transparent),
      child: Text(label),
    ),
  );
}
