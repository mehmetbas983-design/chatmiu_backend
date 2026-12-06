import 'dart:async';
import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:material_ui/material_ui.dart';

class VoiceMessageBubble extends StatefulWidget {
  const VoiceMessageBubble({super.key, required this.text, required this.outgoing});
  final String text;
  final bool outgoing;

  @override
  State<VoiceMessageBubble> createState() => _VoiceMessageBubbleState();
}

class _VoiceMessageBubbleState extends State<VoiceMessageBubble> {
  final AudioPlayer _player = AudioPlayer();
  bool isPlaying = false;
  double progress = 0.0;
  Timer? _mockTimer;
  StreamSubscription? _posSub;
  StreamSubscription? _durSub;
  StreamSubscription? _stateSub;
  StreamSubscription? _completeSub;
  Duration? _duration;

  @override
  void initState() {
    super.initState();
    _stateSub = _player.onPlayerStateChanged.listen((state) {
      if (!mounted) return;
      setState(() {
        isPlaying = state == PlayerState.playing;
      });
    });
    _posSub = _player.onPositionChanged.listen((pos) {
      if (!mounted) return;
      setState(() {
        if (_duration != null && _duration!.inMilliseconds > 0) {
          progress = (pos.inMilliseconds / _duration!.inMilliseconds).clamp(0.0, 1.0);
        }
      });
    });
    _durSub = _player.onDurationChanged.listen((dur) {
      if (!mounted) return;
      setState(() {
        _duration = dur;
      });
    });
    _completeSub = _player.onPlayerComplete.listen((_) {
      if (!mounted) return;
      setState(() {
        isPlaying = false;
        progress = 0.0;
      });
    });
  }

  @override
  void dispose() {
    _mockTimer?.cancel();
    _posSub?.cancel();
    _durSub?.cancel();
    _stateSub?.cancel();
    _completeSub?.cancel();
    _player.dispose();
    super.dispose();
  }

  Future<void> _togglePlay() async {
    final parts = widget.text.split('|');
    final audioSource = parts.length > 1 ? parts[1].trim() : null;

    if (audioSource == null || audioSource.isEmpty) {
      // Mock animation for legacy or demo voice messages without audio URL
      if (isPlaying) {
        _mockTimer?.cancel();
        setState(() => isPlaying = false);
      } else {
        setState(() {
          isPlaying = true;
          if (progress >= 1.0) progress = 0.0;
        });
        _mockTimer?.cancel();
        _mockTimer = Timer.periodic(const Duration(milliseconds: 200), (timer) {
          if (!mounted) return;
          setState(() {
            progress += 0.05;
            if (progress >= 1.0) {
              progress = 1.0;
              isPlaying = false;
              _mockTimer?.cancel();
            }
          });
        });
      }
      return;
    }

    try {
      if (isPlaying) {
        await _player.pause();
      } else {
        if (audioSource.startsWith('http://') || audioSource.startsWith('https://')) {
          await _player.play(UrlSource(audioSource));
        } else {
          final file = File(audioSource);
          if (await file.exists()) {
            await _player.play(DeviceFileSource(audioSource));
          } else {
            if (mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Ses dosyası yerel cihazda bulunamadı.')),
              );
            }
          }
        }
      }
    } catch (e) {
      debugPrint('Voice playback error: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Ses oynatılamadı: $e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final parts = widget.text.split('|');
    final displayText = parts[0];

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            icon: Icon(
              isPlaying ? Icons.pause_circle_filled : Icons.play_circle_fill,
              color: Colors.white,
              size: 32,
            ),
            onPressed: _togglePlay,
          ),
          const SizedBox(width: 4),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.mic, color: Colors.white70, size: 14),
                  const SizedBox(width: 4),
                  Text(
                    displayText,
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              SizedBox(
                width: 130,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: progress,
                    backgroundColor: Colors.white24,
                    valueColor: const AlwaysStoppedAnimation<Color>(Colors.white),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
