import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';

import 'live_demo_chat_store.dart';

// Chrome reports an occluded window as hidden even when its tab is still open.
bool demoPresenceRunsIn(AppLifecycleState state, {required bool isWeb}) =>
    isWeb
        ? state != AppLifecycleState.detached
        : state == AppLifecycleState.resumed || state == AppLifecycleState.inactive;

class DemoPresencePublisher extends StatefulWidget {
  const DemoPresencePublisher({super.key, required this.child});

  final Widget child;

  @override
  State<DemoPresencePublisher> createState() => _DemoPresencePublisherState();
}

class _DemoPresencePublisherState extends State<DemoPresencePublisher>
    with WidgetsBindingObserver {
  LiveDemoChatStore? _store;
  DocumentReference<Map<String, dynamic>>? _session;
  StreamSubscription<bool>? _access;
  StreamSubscription<bool>? _preference;
  Timer? _heartbeat;
  bool _allowed = false;
  bool _sharesStatus = false;
  bool _sessionActive = true;
  bool _published = false;
  bool _syncing = false;
  bool _closed = false;

  bool get _shouldPublish =>
      _allowed && _sharesStatus && _sessionActive && !_closed;

  @override
  void initState() {
    super.initState();
    final store = LiveDemoChatStore.forCurrentAccount();
    if (store == null) return;

    _store = store;
    _session = store.newPresenceSession();
    final binding = WidgetsBinding.instance;
    final state = binding.lifecycleState;
    _sessionActive = state == null || demoPresenceRunsIn(state, isWeb: kIsWeb);
    binding.addObserver(this);
    _access = store.watchAccess().listen(
      _setAccess,
      onError: (Object _) => _setAccess(false),
    );
    _preference = store.watchPresencePreference().listen(
      _setPreference,
      onError: (Object _) => _setPreference(false),
    );
    _heartbeat = Timer.periodic(
      const Duration(seconds: 15),
      (_) => unawaited(_sync()),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _sessionActive = demoPresenceRunsIn(state, isWeb: kIsWeb);
    unawaited(_sync());
  }

  void _setAccess(bool allowed) {
    _allowed = allowed;
    unawaited(_sync());
  }

  void _setPreference(bool sharesStatus) {
    _sharesStatus = sharesStatus;
    unawaited(_sync());
  }

  Future<void> _sync() async {
    final store = _store;
    final session = _session;
    if (store == null || session == null || _syncing) return;

    final publish = _shouldPublish;
    if (!publish && !_published) return;
    _syncing = true;
    try {
      await store.writePresence(session, online: publish);
      _published = publish;
    } on FirebaseException {
      // A disconnected device cannot renew its server-side lease.
    } finally {
      _syncing = false;
      if (publish != _shouldPublish) unawaited(_sync());
    }
  }

  @override
  void dispose() {
    _closed = true;
    WidgetsBinding.instance.removeObserver(this);
    _heartbeat?.cancel();
    unawaited(_access?.cancel());
    unawaited(_preference?.cancel());
    unawaited(_sync());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class DemoPresenceDot extends StatefulWidget {
  const DemoPresenceDot({
    super.key,
    required this.watch,
    this.now = DateTime.now,
  });

  final Stream<List<DateTime>?> Function() watch;
  final DateTime Function() now;

  @override
  State<DemoPresenceDot> createState() => _DemoPresenceDotState();
}

class _DemoPresenceDotState extends State<DemoPresenceDot>
    with WidgetsBindingObserver {
  StreamSubscription<List<DateTime>?>? _subscription;
  Timer? _expiryTimer;
  Timer? _retryTimer;
  DateTime? _expiresAt;
  bool _canShowStatus = false;
  bool? _online;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _subscribe();
  }

  void _subscribe() {
    _subscription = widget.watch().listen(
      _updateSessions,
      onError: (Object _) => _hideAndRetry(),
      onDone: _hideAndRetry,
      cancelOnError: true,
    );
  }

  void _updateSessions(List<DateTime>? seen) {
    _canShowStatus = seen != null;
    DateTime? latest;
    for (final seenAt in seen ?? const <DateTime>[]) {
      if (latest == null || seenAt.isAfter(latest)) latest = seenAt;
    }
    _expiresAt = latest?.add(demoPresenceLifetime);
    _refresh();
  }

  void _hideAndRetry() {
    if (!mounted) return;
    _subscription = null;
    _updateSessions(null);
    _retryTimer?.cancel();
    _retryTimer = Timer(const Duration(seconds: 10), _subscribe);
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
    final bool? online = _canShowStatus
        ? remaining != null && remaining > Duration.zero
        : null;

    // Firestore does not emit a snapshot merely because a timestamp ages out.
    if (remaining != null && online == true) {
      _expiryTimer = Timer(remaining, _refresh);
    }
    if (online != _online) setState(() => _online = online);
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
    final online = _online;
    if (online == null) return const SizedBox.shrink();
    return Tooltip(
      message: online ? 'Çevrim içi' : 'Çevrim dışı',
      child: DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: online ? Colors.greenAccent : Colors.grey,
        ),
        child: const SizedBox.square(dimension: 9),
      ),
    );
  }
}
