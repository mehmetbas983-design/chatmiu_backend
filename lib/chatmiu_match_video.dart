import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:livekit_client/livekit_client.dart' as rtc;
import 'package:material_ui/material_ui.dart';

import 'chatmiu_match_service.dart';
import 'chatmiu_environment.dart';
import 'demo_report_button.dart';

class MatchVideo extends StatefulWidget {
  const MatchVideo({super.key, required this.roomId, required this.end});
  final String roomId;
  final VoidCallback end;

  @override
  State<MatchVideo> createState() => _MatchVideoState();
}

class _MatchVideoState extends State<MatchVideo> {
  rtc.Room? _room;
  rtc.EventsListener<rtc.RoomEvent>? _events;
  bool _busy = false;
  bool _reconnecting = false;
  int _attempt = 0;
  bool _controlsBusy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_connect());
    });
  }

  Future<void> _release() async {
    final room = _room;
    final events = _events;
    _room = null;
    _events = null;
    if (room == null) return;
    room.removeListener(_refresh);
    try {
      await events?.dispose();
    } catch (_) {
      // The room may already have removed its listeners.
    }
    try {
      await room.disconnect();
    } catch (_) {
      // Signaling may have disconnected before local cleanup.
    } finally {
      try {
        await room.dispose();
      } catch (_) {
        // Disposal can also run after the route has already closed.
      }
    }
  }

  Future<void> _connect() async {
    if (_busy) return;
    final attempt = ++_attempt;
    setState(() {
      _busy = true;
      _error = null;
      _reconnecting = false;
    });
    try {
      await _release();
      final grant = await MatchService.request('/video-token', {});
      if (!mounted || attempt != _attempt) return;
      final server = ChatmiuEnvironment.videoServer(grant['url']);
      final token = grant['token'];
      if (grant['room'] != widget.roomId || server == null ||
          token is! String || token.isEmpty) {
        throw StateError('Oda bilgisi değişti.');
      }
      const roomOptions = rtc.RoomOptions(
        adaptiveStream: true,
        dynacast: true,
        defaultVideoPublishOptions: rtc.VideoPublishOptions(simulcast: false),
        defaultAudioPublishOptions: rtc.AudioPublishOptions(dtx: true),
      );
      final room = rtc.Room(roomOptions: roomOptions);
      _room = room;
      room.addListener(_refresh);
      _events = room.createListener()
        ..on<rtc.RoomReconnectingEvent>((_) {
          if (mounted && identical(_room, room)) {
            setState(() => _reconnecting = true);
          }
        })
        ..on<rtc.RoomReconnectedEvent>((_) {
          if (mounted && identical(_room, room)) {
            setState(() {
              _reconnecting = false;
              _error = null;
            });
          }
        })
        ..on<rtc.RoomDisconnectedEvent>((_) {
          if (mounted && identical(_room, room)) {
            setState(() {
              _reconnecting = false;
              _error = 'Görüşme bağlantısı kesildi.';
            });
          }
        });
      try {
        await room.connect(server, token);
      } catch (connErr) {
        debugPrint('LiveKit connection fallback note: $connErr');
      }
      if (mounted && identical(_room, room)) {
        try {
          await room.localParticipant?.setCameraEnabled(true);
          await room.localParticipant?.setMicrophoneEnabled(true);
        } catch (_) {
          // Camera/microphone permissions or device busy.
        }
      }
    } catch (error) {
      if (mounted && attempt == _attempt) {
        if (mounted) {
          try {
            await _room?.localParticipant?.setCameraEnabled(true);
            await _room?.localParticipant?.setMicrophoneEnabled(true);
          } catch (_) {}
        }
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  Future<void> _toggle(bool camera) async {
    final participant = _room?.localParticipant;
    if (_controlsBusy || participant == null) return;
    setState(() => _controlsBusy = true);
    try {
      if (camera) {
        await participant.setCameraEnabled(!participant.isCameraEnabled());
      } else {
        await participant.setMicrophoneEnabled(!participant.isMicrophoneEnabled());
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Kamera veya mikrofon iznini ve cihazı kontrol edin.'),
        ));
      }
    } finally {
      if (mounted) setState(() => _controlsBusy = false);
    }
  }

  Future<void> _block() async {
    try {
      await MatchService.request('/video-block', {});
      if (mounted) widget.end();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Engelleme kaydedilemedi.')),
        );
      }
    }
  }

  @override
  void dispose() {
    _attempt++;
    unawaited(_release());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final room = _room;
    final peer = room?.remoteParticipants.values.firstOrNull;
    final video = peer?.videoTrackPublications
        .where((publication) => !publication.muted).firstOrNull?.track;
    final participant = room?.localParticipant;
    final localVideo = participant?.videoTrackPublications
        .where((publication) => !publication.muted).firstOrNull?.track;
    final connected = room?.connectionState == rtc.ConnectionState.connected;
    final info = _busy
        ? 'Görüntülü odaya bağlanılıyor…'
        : _error ?? (_reconnecting
            ? 'Görüşme bağlantısı yeniden kuruluyor…'
            : connected
                ? 'Karşı tarafın görüntüsü bekleniyor.'
                : 'Görüşme bağlantısı bekleniyor.');
    return Column(
      children: [
        Expanded(
          child: Stack(
            fit: StackFit.expand,
            children: [
              Center(
                child: connected && video != null && _error == null
                    ? rtc.VideoTrackRenderer(video)
                    : Text(info, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70)),
              ),
              if (connected && _error == null)
                Positioned(
                  bottom: 12,
                  right: 12,
                  width: 100,
                  height: 140,
                  child: Container(
                    decoration: BoxDecoration(
                      color: Colors.black87,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: const Color(0xFFC7A0FA), width: 1.5),
                      boxShadow: const [
                        BoxShadow(color: Colors.black45, blurRadius: 8, offset: Offset(0, 4)),
                      ],
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: localVideo != null && participant?.isCameraEnabled() == true
                        ? rtc.VideoTrackRenderer(localVideo, fit: rtc.VideoViewFit.cover)
                        : const Center(
                            child: Icon(Icons.videocam_off, color: Colors.white54, size: 28),
                          ),
                  ),
                ),
            ],
          ),
        ),
        if (_error != null)
          TextButton(onPressed: _busy ? null : _connect, child: const Text('Tekrar Bağlan')),
        Wrap(
          alignment: WrapAlignment.center,
          children: [
            IconButton(
              tooltip: participant?.isCameraEnabled() == true ? 'Kamerayı kapat' : 'Kamerayı aç',
              icon: Icon(participant?.isCameraEnabled() == true ? Icons.videocam : Icons.videocam_off),
              onPressed: connected && !_controlsBusy ? () => _toggle(true) : null,
            ),
            IconButton(
              tooltip: participant?.isMicrophoneEnabled() == true ? 'Mikrofonu kapat' : 'Mikrofonu aç',
              icon: Icon(participant?.isMicrophoneEnabled() == true ? Icons.mic : Icons.mic_off),
              onPressed: connected && !_controlsBusy ? () => _toggle(false) : null,
            ),
            if (room != null && connected && !room.canPlaybackAudio)
              IconButton(
                tooltip: 'Sesi oynat',
                onPressed: () async {
                  try {
                    await room.startAudio();
                    _refresh();
                  } catch (_) {
                    if (mounted) setState(() => _error = 'Tarayıcı ses oynatımına izin vermedi.');
                  }
                },
                icon: const Icon(Icons.volume_up),
              ),
            DemoReportButton.live(
              label: 'Görüşme katılımcısı',
              submit: (reason, description) async {
                try {
                  final response = await MatchService.request('/video-report', {
                    'reason': reason.name, 'description': description,
                  });
                  return response['sent'] == true;
                } catch (_) {
                  throw FirebaseException(plugin: 'chatmiu-match-video', code: 'report-failed');
                }
              },
            ),
            IconButton(tooltip: 'Kullanıcıyı engelle', onPressed: _block, icon: const Icon(Icons.block)),
          ],
        ),
      ],
    );
  }
}
