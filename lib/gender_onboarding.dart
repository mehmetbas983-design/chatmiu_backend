import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:material_ui/material_ui.dart';

const declaredGenderField = 'declaredGender';

enum DeclaredGender { male, female }

class GenderOnboarding extends StatefulWidget {
  const GenderOnboarding({
    super.key,
    required this.savedGender,
    required this.save,
    required this.onExit,
    required this.child,
  });

  final Object? savedGender;
  final Future<void> Function(DeclaredGender) save;
  final Future<void> Function() onExit;
  final Widget child;

  @override
  State<GenderOnboarding> createState() => _GenderOnboardingState();
}

class _GenderOnboardingState extends State<GenderOnboarding> {
  DeclaredGender? _selection;
  bool _saving = false;
  bool _saved = false;
  String? _error;

  Future<void> _submit() async {
    final selection = _selection;
    if (_saving || selection == null) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.save(selection);
      if (mounted) setState(() => _saved = true);
    } catch (error) {
      if (mounted) {
        setState(() => _error = error is FirebaseException && error.code == 'permission-denied'
            ? 'Profil kaydı için izin verilmedi. Tekrar deneyebilir veya çıkış yapabilirsiniz.'
            : 'Seçiminiz kaydedilemedi. Bağlantınızı kontrol edip tekrar deneyin.');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_saved || DeclaredGender.values.any((gender) => gender.name == widget.savedGender)) {
      return widget.child;
    }
    return PopScope(
      canPop: false,
      child: Scaffold(
        backgroundColor: const Color(0xFF211633),
        appBar: AppBar(automaticallyImplyLeading: false, title: const Text('Cinsiyetini Seç')),
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460),
                child: Card(
                  color: const Color(0xFF38254F),
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Text('Seçiminiz eşleşme ve jeton kurallarına uygulanır. '
                            'Yanlış seçimleri düzeltmek için Yardım ve Destek bölümünü kullanın.'),
                        const SizedBox(height: 20),
                        Wrap(
                          spacing: 12,
                          children: [
                            for (final gender in DeclaredGender.values)
                              ChoiceChip(
                                label: Text(gender == DeclaredGender.male ? 'Erkek' : 'Kadın'),
                                selected: _selection == gender,
                                onSelected: _saving ? null : (_) => setState(() {
                                  _selection = gender;
                                  _error = null;
                                }),
                              ),
                          ],
                        ),
                        const SizedBox(height: 20),
                        if (_error case final error?) ...[
                          Semantics(liveRegion: true, child: Text(error)),
                          const SizedBox(height: 12),
                        ],
                        FilledButton(
                          onPressed: _saving || _selection == null ? null : _submit,
                          child: _saving
                              ? const SizedBox.square(
                                  dimension: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2, semanticsLabel: 'Seçim kaydediliyor',
                                  ),
                                )
                              : const Text('Devam Et'),
                        ),
                        TextButton(onPressed: _saving ? null : widget.onExit, child: const Text('Çıkış Yap')),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
