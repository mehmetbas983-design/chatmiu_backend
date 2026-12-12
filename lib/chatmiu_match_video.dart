import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:livekit_client/livekit_client.dart' as rtc;
import 'package:material_ui/material_ui.dart';

import 'chatmiu_match_service.dart';
import 'chatmiu_environment.dart';
import 'demo_report_button.dart';

class MatchVideo extends StatefulWidget {
  const MatchVideo({
    super.key,
    required this.roomId,
    required this.end,
    this.sessionError,
  });

  final String roomId;
  final VoidCallback end;
  final String? sessionError;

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
      await room.connect(server, token);
      if (mounted && identical(_room, room)) {
        try {
          await room.localParticipant?.setCameraEnabled(true);
          await room.localParticipant?.setMicrophoneEnabled(true);
        } catch (_) {
          // Camera/microphone permissions or device busy.
        }
      }
    } catch (_) {
      await _release();
      if (mounted && attempt == _attempt) {
        setState(() {
          _error = 'Görüşme bağlantısı kurulamadı. Tekrar deneyin.';
        });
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
    final cameraOn = participant?.isCameraEnabled() == true;
    final micOn = participant?.isMicrophoneEnabled() == true;
    final canControl = connected && !_controlsBusy;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final previewHeight = (constraints.maxHeight * .27).clamp(0.0, 168.0).toDouble();
              return Stack(
                fit: StackFit.expand,
                children: [
                  if (connected && video != null && _error == null)
                    rtc.VideoTrackRenderer(video, fit: rtc.VideoViewFit.cover)
                  else
                    Center(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(24, 60, 24, 20),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (_busy || _reconnecting)
                              const CircularProgressIndicator(strokeWidth: 2)
                            else
                              const Icon(Icons.videocam_off_outlined, color: Colors.white54, size: 32),
                            const SizedBox(height: 12),
                            Text(info, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70)),
                            if (_error != null)
                              TextButton(onPressed: _busy ? null : _connect, child: const Text('Tekrar bağlan')),
                          ],
                        ),
                      ),
                    ),
                  if (connected && _error == null && previewHeight >= 56)
                    PositionedDirectional(
                      end: 16,
                      bottom: 14,
                      width: previewHeight * .71,
                      height: previewHeight,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(18),
                          boxShadow: const [
                            BoxShadow(color: Colors.black54, blurRadius: 16, offset: Offset(0, 5)),
                          ],
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(18),
                          child: ColoredBox(
                            color: const Color(0xFF202028),
                            child: cameraOn && localVideo != null
                                ? rtc.VideoTrackRenderer(localVideo, fit: rtc.VideoViewFit.cover)
                                : const Center(
                                    child: Icon(Icons.videocam_off_outlined, color: Colors.white54),
                                  ),
                          ),
                        ),
                      ),
                    ),
                  Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    child: DecoratedBox(
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Color(0xDD101015), Color(0x00101015)],
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 4, 8, 12),
                        child: IconButtonTheme(
                          data: IconButtonThemeData(
                            style: IconButton.styleFrom(foregroundColor: Colors.white),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  connected ? 'Görüntülü görüşme' : 'Görüşme bağlanıyor…',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
                                ),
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
                              IconButton(
                                tooltip: 'Kullanıcıyı engelle',
                                onPressed: _block,
                                icon: const Icon(Icons.block_outlined),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
        if (widget.sessionError case final error?)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
            child: Text(error, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70)),
          ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          child: Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 8,
            children: [
              _callControl(
                icon: micOn ? Icons.mic_rounded : Icons.mic_off_rounded,
                label: micOn ? 'Mikrofonu kapat' : 'Mikrofonu aç',
                onPressed: canControl ? () => _toggle(false) : null,
                enabled: micOn,
              ),
              _callControl(
                icon: cameraOn ? Icons.videocam_rounded : Icons.videocam_off_rounded,
                label: cameraOn ? 'Kamerayı kapat' : 'Kamerayı aç',
                onPressed: canControl ? () => _toggle(true) : null,
                enabled: cameraOn,
              ),
              if (room != null && connected && !room.canPlaybackAudio)
                _callControl(
                  icon: Icons.volume_up_rounded,
                  label: 'Sesi oynat',
                  onPressed: () async {
                    try {
                      await room.startAudio();
                      _refresh();
                    } catch (_) {
                      if (mounted) setState(() => _error = 'Tarayıcı ses oynatımına izin vermedi.');
                    }
                  },
                  enabled: true,
                ),
              FilledButton.icon(
                onPressed: widget.end,
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFFC92242),
                  foregroundColor: Colors.white,
                  minimumSize: const Size(0, 52),
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                ),
                icon: const Icon(Icons.call_end_rounded),
                label: const Text('Bitir'),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _callControl({
    required IconData icon,
    required String label,
    required VoidCallback? onPressed,
    required bool enabled,
  }) {
    return IconButton.filled(
      tooltip: label,
      onPressed: onPressed,
      style: IconButton.styleFrom(
        backgroundColor: enabled ? const Color(0xFF262630) : const Color(0xFFE2D7F4),
        foregroundColor: enabled ? Colors.white : const Color(0xFF211831),
        disabledBackgroundColor: const Color(0xFF202028),
        disabledForegroundColor: Colors.white38,
        minimumSize: const Size.square(52),
      ),
      icon: Icon(icon),
    );
  }
}
