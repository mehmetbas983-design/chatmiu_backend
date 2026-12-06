import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:material_ui/material_ui.dart';

import 'chatmiu_brand.dart';
import 'chatmiu_theme.dart';
import 'gender_onboarding.dart';
import 'live_demo_chat_store.dart';

const adultDeclarationField = 'declaredAdult';

class BirthDateSelector extends StatelessWidget {
  const BirthDateSelector({
    super.key,
    required this.selectedDay,
    required this.selectedMonth,
    required this.selectedYear,
    required this.onChanged,
  });

  final int? selectedDay;
  final int? selectedMonth;
  final int? selectedYear;
  final void Function(int? day, int? month, int? year) onChanged;

  static const months = [
    'Ocak', 'Şubat', 'Mart', 'Nisan', 'Mayıs', 'Haziran',
    'Temmuz', 'Ağustos', 'Eylül', 'Ekim', 'Kasım', 'Aralık'
  ];

  @override
  Widget build(BuildContext context) {
    final currentYear = DateTime.now().year;
    final years = List.generate(85, (index) => currentYear - 18 - index);
    final days = List.generate(31, (index) => index + 1);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Doğum Tarihinizi Seçin',
          style: TextStyle(
            color: Colors.white,
            fontSize: 18,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 8),
        const Text(
          'Uygulamayı kullanabilmek için 18 yaşında veya üzerinde olmanız gerekmektedir.',
          style: TextStyle(color: ChatmiuTheme.muted, fontSize: 13),
        ),
        const SizedBox(height: 20),
        Row(
          children: [
            // Day
            Expanded(
              flex: 3,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                decoration: BoxDecoration(
                  color: ChatmiuTheme.panel,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: ChatmiuTheme.outline),
                ),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<int>(
                    value: selectedDay,
                    hint: const Text('Gün', style: TextStyle(color: ChatmiuTheme.muted)),
                    dropdownColor: ChatmiuTheme.panel,
                    style: const TextStyle(color: Colors.white, fontSize: 14),
                    items: days.map((day) => DropdownMenuItem(
                      value: day,
                      child: Text('$day', style: const TextStyle(color: Colors.white)),
                    )).toList(),
                    onChanged: (day) => onChanged(day, selectedMonth, selectedYear),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 6),
            // Month
            Expanded(
              flex: 5,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                decoration: BoxDecoration(
                  color: ChatmiuTheme.panel,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: ChatmiuTheme.outline),
                ),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<int>(
                    value: selectedMonth,
                    hint: const Text('Ay', style: TextStyle(color: ChatmiuTheme.muted)),
                    dropdownColor: ChatmiuTheme.panel,
                    style: const TextStyle(color: Colors.white, fontSize: 14),
                    items: List.generate(12, (index) => DropdownMenuItem(
                      value: index + 1,
                      child: Text(months[index], style: const TextStyle(color: Colors.white)),
                    )),
                    onChanged: (month) => onChanged(selectedDay, month, selectedYear),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 6),
            // Year
            Expanded(
              flex: 4,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  color: ChatmiuTheme.panel,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: ChatmiuTheme.outline),
                ),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<int>(
                    value: selectedYear,
                    hint: const Text('Yıl', style: TextStyle(color: ChatmiuTheme.muted)),
                    dropdownColor: ChatmiuTheme.panel,
                    style: const TextStyle(color: Colors.white, fontSize: 15),
                    items: years.map((year) => DropdownMenuItem(
                      value: year,
                      child: Text('$year', style: const TextStyle(color: Colors.white)),
                    )).toList(),
                    onChanged: (year) => onChanged(selectedDay, selectedMonth, year),
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class AdultDeclarationGate extends StatefulWidget {
  const AdultDeclarationGate({super.key, required this.user, required this.child, required this.onExit});
  final User user;
  final Widget child;
  final VoidCallback onExit;

  @override
  State<AdultDeclarationGate> createState() => _AdultDeclarationGateState();
}

class _AdultDeclarationGateState extends State<AdultDeclarationGate> {
  late final _profile = FirebaseFirestore.instance.collection('users').doc(widget.user.uid);
  late Future<DocumentSnapshot<Map<String, dynamic>>> _lookup = _read();
  final _username = TextEditingController();
  int? _selectedDay;
  int? _selectedMonth;
  int? _selectedYear;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _username.dispose();
    super.dispose();
  }

  int? get _calculatedAge {
    if (_selectedDay == null || _selectedMonth == null || _selectedYear == null) return null;
    final today = DateTime.now();
    int age = today.year - _selectedYear!;
    if (today.month < _selectedMonth! || (today.month == _selectedMonth! && today.day < _selectedDay!)) {
      age--;
    }
    return age;
  }

  bool get _isAdult {
    final age = _calculatedAge;
    return age != null && age >= 18;
  }

  Future<DocumentSnapshot<Map<String, dynamic>>> _read() =>
      _profile.get(const GetOptions(source: Source.server));

  Future<void> _save() async {
    if (_busy || !_isAdult || FirebaseAuth.instance.currentUser?.uid != widget.user.uid) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final username = _username.text.trim();
      final userDoc = await _profile.get();
      final uname = userDoc.data()?['username'] as String? ?? (username.isNotEmpty ? username : 'Kullanıcı');

      await FirebaseFirestore.instance.runTransaction((transaction) async {
        final profile = await transaction.get(_profile);
        if (profile.data()?[adultDeclarationField] == true) return;
        if (!profile.exists && username.isEmpty) return;
        transaction.set(_profile, {
          if (!profile.exists) ...{
            'username': uname,
            'bio': '',
            'createdAt': FieldValue.serverTimestamp(),
          },
          adultDeclarationField: true,
          'birthDate': {
            'day': _selectedDay,
            'month': _selectedMonth,
            'year': _selectedYear,
          },
          'age': _calculatedAge,
          'adultDeclaredAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      });

      await LiveDemoChatStore.ensureWelcomeAndAccess(widget.user.uid, uname);

      try {
        final tickets = await FirebaseFirestore.instance
            .collection('chatmiuSupportTickets')
            .where('owner', isEqualTo: widget.user.uid)
            .limit(1)
            .get();
        if (tickets.docs.isEmpty) {
          final ticketRef = FirebaseFirestore.instance.collection('chatmiuSupportTickets').doc();
          final eventRef = ticketRef.collection('events').doc();
          await FirebaseFirestore.instance.runTransaction((transaction) async {
            transaction.set(ticketRef, {
              'owner': widget.user.uid,
              'category': 'account',
              'status': 'waiting',
              'updatedAt': FieldValue.serverTimestamp(),
              'lastEvent': eventRef.id,
              'lastUserEvent': eventRef.id,
              'staffReadEvent': '',
            });
            transaction.set(eventRef, {
              'kind': 'message',
              'body': '🎉 Chatmiu Ailesine Hoş Geldin! 💜\n\n'
                      'Merhaba $uname! Chatmiu dünyasına katıldığın için çok heyecanlıyız. 🚀\n'
                      'Burada yeni insanlarla tanışabilir, canlı yayınları keşfedebilir, harika hediyeler gönderebilir ve güvenli bir şekilde sohbet edebilirsin. ✨\n\n'
                      'Herhangi bir sorunda, önerinde veya yardıma ihtiyaç duyduğunda \'Yardım ve Destek\' bölümünden bize dilediğin zaman ulaşabilirsin. 🤝\n\n'
                      'Keyifli sohbetler dileriz! 🌟',
              'actor': 'chatmiu_system',
              'createdAt': FieldValue.serverTimestamp(),
            });
          });
        }
      } catch (e) {
        debugPrint('Chatmiu Welcome Message Error: $e');
      }
      if (mounted) setState(() { _lookup = _read(); });
    } on FirebaseException catch (error) {
      assert(() {
        debugPrint('Chatmiu Firestore: operation=complete-profile code=${error.code}');
        return true;
      }());
      if (mounted) {
        setState(() => _error = error.code == 'permission-denied'
            ? 'Profil kaydı için izin verilmedi. Destek ile iletişime geçin.'
            : 'Profil bilgileri kaydedilemedi. Tekrar deneyin.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _saveGender(DeclaredGender gender) async {
    final uid = widget.user.uid;
    if (FirebaseAuth.instance.currentUser?.uid != uid) {
      throw StateError('Oturum değişti.');
    }
    await FirebaseFirestore.instance.runTransaction((transaction) async {
      final profile = (await transaction.get(_profile)).data();
      if (FirebaseAuth.instance.currentUser?.uid != uid ||
          profile?[adultDeclarationField] != true) {
        throw StateError('Profil oturumu doğrulanamadı.');
      }
      final saved = profile?[declaredGenderField];
      if (DeclaredGender.values.any((gender) => gender.name == saved)) return;
      transaction.update(_profile, {declaredGenderField: gender.name});
    });
    if (FirebaseAuth.instance.currentUser?.uid != uid) {
      throw StateError('Oturum değişti.');
    }
  }

  Future<void> _exit() async {
    await FirebaseAuth.instance.signOut();
    if (mounted) widget.onExit();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<DocumentSnapshot<Map<String, dynamic>>>(
    future: _lookup,
    builder: (context, snapshot) {
      if (snapshot.connectionState == ConnectionState.waiting) {
        return const ChatmiuSplash();
      }
      if (snapshot.connectionState == ConnectionState.done &&
          snapshot.data?.data()?[adultDeclarationField] == true &&
          FirebaseAuth.instance.currentUser?.uid == widget.user.uid) {
        return GenderOnboarding(
          key: ValueKey(widget.user.uid),
          savedGender: snapshot.data?.data()?[declaredGenderField],
          save: _saveGender,
          onExit: _exit,
          child: widget.child,
        );
      }
      return Scaffold(
        backgroundColor: ChatmiuTheme.background,
        appBar: AppBar(
          title: const Text('Doğum Tarihi / Yaş Doğrulama', style: TextStyle(color: Colors.white)),
          backgroundColor: ChatmiuTheme.background,
        ),
        body: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (snapshot.connectionState != ConnectionState.done)
                    const Center(child: CircularProgressIndicator())
                  else if (snapshot.hasError)
                    TextButton(
                      onPressed: () => setState(() { _lookup = _read(); }),
                      child: const Text('Beyan okunamadı. Tekrar dene', style: TextStyle(color: ChatmiuTheme.accent)),
                    )
                  else ...[
                    if (snapshot.data?.exists == false) ...[
                      TextField(
                        controller: _username,
                        enabled: !_busy,
                        style: const TextStyle(color: Colors.white),
                        decoration: InputDecoration(
                          labelText: 'Kullanıcı adı',
                          labelStyle: const TextStyle(color: ChatmiuTheme.muted),
                          filled: true,
                          fillColor: ChatmiuTheme.panel,
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
                        ),
                        onChanged: (_) => setState(() {}),
                      ),
                      const SizedBox(height: 24),
                    ],
                    BirthDateSelector(
                      selectedDay: _selectedDay,
                      selectedMonth: _selectedMonth,
                      selectedYear: _selectedYear,
                      onChanged: (day, month, year) => setState(() {
                        _selectedDay = day;
                        _selectedMonth = month;
                        _selectedYear = year;
                      }),
                    ),
                    const SizedBox(height: 20),
                    if (_calculatedAge != null && !_isAdult)
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: Colors.redAccent.withOpacity(0.15),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: Colors.redAccent.withOpacity(0.5)),
                        ),
                        child: Text(
                          'Yaşınız hesaplandı: $_calculatedAge. Uygulamayı kullanabilmek için 18 yaşında veya üzerinde olmanız gerekir.',
                          style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w500),
                        ),
                      ),
                    if (_error case final message?) ...[
                      const SizedBox(height: 12),
                      Text(message, style: const TextStyle(color: Colors.redAccent)),
                    ],
                    const SizedBox(height: 28),
                    Container(
                      width: double.infinity,
                      height: 56,
                      decoration: BoxDecoration(
                        gradient: _isAdult && (snapshot.data?.exists == true || _username.text.trim().isNotEmpty)
                            ? ChatmiuTheme.actionGradient
                            : null,
                        color: _isAdult && (snapshot.data?.exists == true || _username.text.trim().isNotEmpty)
                            ? null
                            : ChatmiuTheme.elevatedPanel,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: Colors.transparent,
                          disabledBackgroundColor: Colors.transparent,
                          shadowColor: Colors.transparent,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                        ),
                        onPressed: _busy || !_isAdult ||
                            (snapshot.data?.exists == false && _username.text.trim().isNotEmpty == false)
                            ? null : _save,
                        child: const Text(
                          'Doğum Tarihini Onayla ve Devam Etsin',
                          style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  Center(
                    child: TextButton(
                      onPressed: _busy ? null : _exit,
                      child: const Text('Çıkış Yap', style: TextStyle(color: ChatmiuTheme.muted)),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}
