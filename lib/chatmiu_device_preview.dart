import 'dart:async';

import 'package:livekit_client/livekit_client.dart' as rtc;
import 'package:material_ui/material_ui.dart';

class ChatmiuDevicePreview extends StatefulWidget {
  const ChatmiuDevicePreview({super.key});

  @override
  State<ChatmiuDevicePreview> createState() => _ChatmiuDevicePreviewState();
}

class _ChatmiuDevicePreviewState extends State<ChatmiuDevicePreview>
    with WidgetsBindingObserver {
  rtc.LocalVideoTrack? _camera;
  rtc.LocalAudioTrack? _microphone;
  bool _busy = false;
  String? _error;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  Future<void> _release(rtc.LocalTrack? track) async {
    if (track == null) return;
    try {
      await track.stop();
    } finally {
      await track.dispose();
    }
  }

  void _clear() {
    _generation++;
    final camera = _camera;
    final microphone = _microphone;
    _camera = null;
    _microphone = null;
    unawaited(_release(camera));
    unawaited(_release(microphone));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.detached) {
      setState(_clear);
    }
  }

  Future<void> _toggle(bool camera) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final generation = _generation;
    try {
      if (camera && _camera != null) {
        final track = _camera;
        setState(() => _camera = null);
        await _release(track);
      } else if (!camera && _microphone != null) {
        final track = _microphone;
        setState(() => _microphone = null);
        await _release(track);
      } else if (camera) {
        final track = await rtc.LocalVideoTrack.createCameraTrack();
        if (!mounted || generation != _generation) {
          await _release(track);
          return;
        }
        setState(() => _camera = track);
      } else {
        final track = await rtc.LocalAudioTrack.create();
        if (!mounted || generation != _generation) {
          await _release(track);
          return;
        }
        setState(() => _microphone = track);
      }
    } catch (error) {
      if (mounted) {
        final permissionDenied = RegExp('notallowed|permission.*denied', caseSensitive: false)
            .hasMatch(error.toString());
        setState(() => _error = permissionDenied
            ? 'İzin verilmedi. Tarayıcı veya cihaz ayarlarından izni açabilirsiniz.'
            : 'Cihaz açılamadı. Bağlantısını ve izinlerini kontrol edin.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _clear();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Kamera ve mikrofon önizlemesi'),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).maybePop(),
          child: const Text('Bitir'),
        ),
      ],
    ),
    body: Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 30),
      child: Column(
        children: [
          const Text('Görüntü ve ses cihazınızda kalır. Bu ekranda görüşme açılmaz.',
              textAlign: TextAlign.center),
          const SizedBox(height: 12),
          Expanded(
            child: Center(
              child: switch (_camera) {
                final camera? => rtc.VideoTrackRenderer(camera),
                null => const Icon(Icons.videocam_off_outlined, size: 64),
              },
            ),
          ),
          if (_error case final error?)
            Padding(padding: const EdgeInsets.all(8), child: Text(error)),
          Text(_microphone == null ? 'Mikrofon kapalı' : 'Mikrofon akışı açık'),
          Wrap(
            alignment: WrapAlignment.center,
            children: [
              FilledButton.icon(
                onPressed: _busy ? null : () => _toggle(true),
                icon: const Icon(Icons.videocam_outlined),
                label: Text(_camera == null ? 'Kamerayı aç' : 'Kamerayı kapat'),
              ),
              TextButton.icon(
                onPressed: _busy ? null : () => _toggle(false),
                icon: const Icon(Icons.mic_none),
                label: Text(_microphone == null ? 'Mikrofonu aç' : 'Mikrofonu kapat'),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}
