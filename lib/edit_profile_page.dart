import 'package:material_ui/material_ui.dart';

import 'chatmiu_theme.dart';
import 'adult_declaration.dart';

class EditProfilePage extends StatefulWidget {
  final String name;
  final String bio;
  final int? birthDay;
  final int? birthMonth;
  final int? birthYear;

  const EditProfilePage({
    super.key,
    this.name = '',
    this.bio = '',
    this.birthDay,
    this.birthMonth,
    this.birthYear,
  });

  @override
  State<EditProfilePage> createState() => _EditProfilePageState();
}

class _EditProfilePageState extends State<EditProfilePage> {
  late final nameController = TextEditingController(text: widget.name);
  late final bioController = TextEditingController(text: widget.bio);
  int? _selectedDay;
  int? _selectedMonth;
  int? _selectedYear;

  @override
  void initState() {
    super.initState();
    _selectedDay = widget.birthDay;
    _selectedMonth = widget.birthMonth;
    _selectedYear = widget.birthYear;
  }

  @override
  void dispose() {
    nameController.dispose();
    bioController.dispose();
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

  @override
  Widget build(BuildContext context) {
    final age = _calculatedAge;
    return Scaffold(
      backgroundColor: ChatmiuTheme.background,
      appBar: AppBar(
        title: const Text('Profili Düzenle'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          const ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.person_outline, color: ChatmiuTheme.accent),
            title: Text('Profil bilgileri'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: nameController,
            decoration: const InputDecoration(
              labelText: 'Kullanıcı Adı',
              prefixIcon: Icon(Icons.alternate_email),
            ),
          ),
          const SizedBox(height: 20),
          TextField(
            controller: bioController,
            maxLines: 3,
            decoration: const InputDecoration(
              labelText: 'Hakkımda',
              alignLabelWithHint: true,
              prefixIcon: Icon(Icons.short_text),
            ),
          ),
          const SizedBox(height: 24),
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
          if (age != null) ...[
            const SizedBox(height: 12),
            Text(
              'Hesaplanan Yaş: $age${age < 18 ? ' (18 yaşından küçükler kaydedemez)' : ''}',
              style: TextStyle(color: age < 18 ? Colors.redAccent : Colors.white54, fontSize: 13),
            ),
          ],
          const SizedBox(height: 30),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF942074),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              foregroundColor: Colors.white,
              minimumSize: const Size(double.infinity, 55),
            ),
            onPressed: age != null && age < 18 ? null : () {
              Navigator.pop(context, {
                'name': nameController.text.trim(),
                'bio': bioController.text.trim(),
                'birthDate': {
                  'day': _selectedDay,
                  'month': _selectedMonth,
                  'year': _selectedYear,
                },
                'age': age,
              });
            },
            child: const Text('Kaydet'),
          ),
        ],
      ),
    );
  }
}