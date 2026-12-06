import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _languages = {
  'tr': 'Türkçe', 'en': 'İngilizce', 'de': 'Almanca', 'fr': 'Fransızca',
  'ar': 'Arapça', 'es': 'İspanyolca', 'ru': 'Rusça', 'id': 'Endonezce',
  'it': 'İtalyanca', 'pt': 'Portekizce', 'uk': 'Ukraynaca', 'nl': 'Felemenkçe',
  'ja': 'Japonca', 'ko': 'Korece', 'zh': 'Çince', 'hi': 'Hintçe',
};

bool get _supported => true;

class MessageTranslationSettings extends StatelessWidget {
  const MessageTranslationSettings({super.key, required this.uid});
  final String uid;

  @override
  Widget build(BuildContext context) {
    if (!_supported) return const SizedBox.shrink();
    return IconButton(
      tooltip: 'Mesaj çevirisi',
      icon: const Icon(Icons.translate),
      onPressed: () => showDialog<void>(
        context: context,
        builder: (_) => _TranslationDialog(uid: uid),
      ),
    );
  }
}

class _TranslationDialog extends StatefulWidget {
  const _TranslationDialog({required this.uid});
  final String uid;

  @override
  State<_TranslationDialog> createState() => _TranslationDialogState();
}

class _TranslationDialogState extends State<_TranslationDialog> {
  late final _settings = _TranslationSettings.forUser(widget.uid);
  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: _settings.language,
    builder: (context, language, _) => AlertDialog(
      title: const Text('Mesaj çevirisi'),
      content: DropdownButton<String>(
        isExpanded: true,
        value: language,
        items: [
          const DropdownMenuItem(value: '', child: Text('Otomatik çeviri kapalı')),
          for (final entry in _languages.entries)
            DropdownMenuItem(value: entry.key, child: Text(entry.value)),
        ],
        onChanged: (value) async {
          if (value == null) return;
          try {
            await _settings.save(value);
          } catch (_) {
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Çeviri tercihi kaydedilemedi.')),
              );
            }
          }
        },
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Kapat')),
      ],
    ),
  );
}

class _TranslationSettings {
  _TranslationSettings(this.uid) {
    unawaited(_restore());
  }
  final String uid;
  static final _users = <String, _TranslationSettings>{};
  static _TranslationSettings forUser(String uid) =>
      _users.putIfAbsent(uid, () => _TranslationSettings(uid));
  final language = ValueNotifier('tr');
  int _revision = 0;
  String get _key => 'message-translation.$uid';

  Future<void> _restore() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(_key);
      if (_revision == 0 && _languages.containsKey(saved)) language.value = saved!;
    } catch (_) {
      // Leave translation off if the stored setting cannot be read.
    }
  }

  Future<void> save(String value) async {
    final revision = ++_revision;
    final prefs = await SharedPreferences.getInstance();
    if (revision != _revision) return;
    if (!await prefs.setString(_key, value)) throw StateError('Preference unavailable');
    if (revision == _revision) language.value = value;
  }
}

class TranslatableMessage extends StatelessWidget {
  const TranslatableMessage({super.key, required this.uid, required this.text});
  final String uid;
  final String text;

  @override
  Widget build(BuildContext context) {
    if (!_supported || text.trim().isEmpty || text.length > 4000) return Text(text);
    return ValueListenableBuilder(
      valueListenable: _TranslationSettings.forUser(uid).language,
      builder: (context, language, _) => language.isEmpty
          ? Text(text)
          : _TranslationResult(key: ValueKey((uid, text, language)), text: text, target: language),
    );
  }
}

class _TranslationResult extends StatefulWidget {
  const _TranslationResult({super.key, required this.text, required this.target});
  final String text;
  final String target;

  @override
  State<_TranslationResult> createState() => _TranslationResultState();
}

class _TranslationResultState extends State<_TranslationResult> {
  late final Future<String?> _future = _translate();
  bool _showOriginal = false;

  Future<String?> _translate() async {
    try {
      final result = await const MethodChannel('chatmiu/translation')
          .invokeMethod<String>('translate', {'text': widget.text, 'target': widget.target});
      return result;
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<String?>(
    future: _future,
    builder: (context, snapshot) {
      final translated = snapshot.data;
      if (translated == null || translated.isEmpty || translated == widget.text) {
        return Text(widget.text);
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(_showOriginal ? widget.text : translated),
          if (!_showOriginal) const Text('Translated by Google Translate',
            style: TextStyle(fontSize: 11)),
          TextButton(
            onPressed: () => setState(() => _showOriginal = !_showOriginal),
            child: Text(_showOriginal ? 'Çeviriyi Gör' : 'Orijinali Gör'),
          ),
        ],
      );
    },
  );
}
