import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:material_ui/material_ui.dart';

const liveDemoTypingLifetime = Duration(seconds: 3);

class LiveDemoTypingSession {
  LiveDemoTypingSession(this._publish);

  final Future<void> Function(bool typing) _publish;
  Timer? _idle;
  bool _active = false;

  void changed(String text) {
    if (text.trim().isEmpty) {
      stop();
      return;
    }
    _idle?.cancel();
    _active = true;
    _idle = Timer(liveDemoTypingLifetime, stop);
    unawaited(_write(true));
  }

  void stop() {
    _idle?.cancel();
    _idle = null;
    if (!_active) return;
    _active = false;
    unawaited(_write(false));
  }

  Future<void> _write(bool typing) async {
    try {
      await _publish(typing);
    } on FirebaseException {
      // Typing is temporary. Rules can deny it if access changes mid-chat.
    }
  }
}

class LiveDemoTypingIndicator extends StatefulWidget {
  const LiveDemoTypingIndicator({
    super.key,
    required this.watch,
    this.now = DateTime.now,
  });

  final Stream<DateTime?> Function() watch;
  final DateTime Function() now;

  @override
  State<LiveDemoTypingIndicator> createState() => _LiveDemoTypingIndicatorState();
}

class _LiveDemoTypingIndicatorState extends State<LiveDemoTypingIndicator>
    with WidgetsBindingObserver {
  StreamSubscription<DateTime?>? _subscription;
  Timer? _expiryTimer;
  Timer? _retryTimer;
  DateTime? _expiresAt;
  bool _visible = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _subscribe();
  }

  void _subscribe() {
    _subscription = widget.watch().listen(
      (updatedAt) {
        _expiresAt = updatedAt?.add(liveDemoTypingLifetime);
        _refresh();
      },
      onError: (Object _) => _hideAndRetry(),
      onDone: _hideAndRetry,
      cancelOnError: true,
    );
  }

  void _hideAndRetry() {
    if (!mounted) return;
    _subscription = null;
    _expiresAt = null;
    _refresh();
    _retryTimer?.cancel();
    _retryTimer = Timer(const Duration(seconds: 5), _subscribe);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed || state == AppLifecycleState.inactive) {
      _refresh();
    }
  }

  void _refresh() {
    if (!mounted) return;
    _expiryTimer?.cancel();
    final remaining = _expiresAt?.difference(widget.now());
    final visible = remaining != null && remaining > Duration.zero;
    if (visible) _expiryTimer = Timer(remaining, _refresh);
    if (visible != _visible) setState(() => _visible = visible);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _expiryTimer?.cancel();
    _retryTimer?.cancel();
    unawaited(_subscription?.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_visible) return const SizedBox.shrink();
    return const Align(
      alignment: Alignment.centerLeft,
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        child: Text(
          'Yazıyor...',
          style: TextStyle(color: Color(0xFFB78AFF), fontSize: 13),
        ),
      ),
    );
  }
}
