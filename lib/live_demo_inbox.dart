import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

typedef InboxThread = ({String id, String peer, Timestamp? deletedAt});
typedef InboxPreview = ({
  String id,
  String senderUid,
  String text,
  Timestamp time,
});

abstract class LiveDemoInboxData {
  String get uid;
  Stream<bool> watchInboxAccess();
  Stream<bool> watchMessageNotifications();
  Stream<List<InboxThread>> watchInboxThreads();
  Stream<Map<String, Timestamp>> watchInboxReads();
  Stream<InboxPreview?> watchInboxPreview(String chatId);
  Future<int> countInboxUnread(String chatId, Timestamp? through);
}

class LiveDemoInbox extends ChangeNotifier {
  LiveDemoInbox(
    this._data, {
    required this._onIncoming,
    void Function(InboxPreview)? onIncomingSound,
    DateTime Function() now = DateTime.now,
  }) : _onIncomingSound = onIncomingSound,
       _startedAt = Timestamp.fromDate(now()) {
    _access = _data.watchInboxAccess().listen(_updateAccess, onError: _onError);
    _settings = _data.watchMessageNotifications().listen(
      (enabled) => _notificationsEnabled = enabled,
      onError: (Object _) => _notificationsEnabled = false,
    );
  }

  final LiveDemoInboxData _data;
  final void Function(InboxPreview) _onIncoming;
  final void Function(InboxPreview)? _onIncomingSound;
  final Timestamp _startedAt;
  late final StreamSubscription<bool> _access;
  late final StreamSubscription<bool> _settings;
  StreamSubscription<List<InboxThread>>? _threads;
  StreamSubscription<Map<String, Timestamp>>? _reads;
  final _entries = <String, _InboxEntry>{};
  Map<String, Timestamp> _through = {};
  bool _readMarkersLoaded = false;
  bool _notificationsEnabled = false;
  bool _allowed = false;
  bool _disposed = false;
  String? activePeer;

  int get totalUnread =>
      _entries.values.fold(0, (total, entry) => total + entry.unread);

  Set<String> get activePeers => _entries.keys.toSet();

  InboxPreview? previewFor(String peer) => _entries[peer]?.preview;
  int unreadFor(String peer) => _entries[peer]?.unread ?? 0;

  int comparePeers(String first, String second) {
    final a = previewFor(first)?.time;
    final b = previewFor(second)?.time;
    if (a == null) return b == null ? 0 : 1;
    if (b == null) return -1;
    return b.compareTo(a);
  }

  void _updateAccess(bool granted) {
    if (_disposed || _allowed == granted) return;
    _allowed = granted;
    if (!granted) {
      _disconnect();
      notifyListeners();
      return;
    }
    _threads = _data.watchInboxThreads().listen(_updateThreads, onError: _onError);
    _reads = _data.watchInboxReads().listen(_updateReads, onError: _onError);
  }

  void _updateThreads(List<InboxThread> threads) {
    if (_disposed || !_allowed) return;
    final peers = threads.map((thread) => thread.peer).toSet();
    for (final peer in _entries.keys.toList()) {
      if (!peers.contains(peer)) {
        unawaited(_entries.remove(peer)?.subscription?.cancel());
      }
    }

    for (final thread in threads) {
      final existing = _entries[thread.peer];
      if (existing != null) {
        if (existing.deletedAt != thread.deletedAt) {
          existing.deletedAt = thread.deletedAt;
          unawaited(_count(existing));
        }
        continue;
      }
      final entry = _InboxEntry(thread.id)..deletedAt = thread.deletedAt;
      _entries[thread.peer] = entry;
      entry.subscription = _data.watchInboxPreview(thread.id).listen(
        (preview) => _updatePreview(thread.peer, entry, preview),
        onError: _onError,
      );
    }
    notifyListeners();
  }

  void _updateReads(Map<String, Timestamp> through) {
    if (_disposed || !_allowed) return;
    final previous = _through;
    _through = through;
    final wasLoaded = _readMarkersLoaded;
    _readMarkersLoaded = true;
    for (final entry in _entries.values) {
      if (!wasLoaded || previous[entry.chatId] != through[entry.chatId]) {
        unawaited(_count(entry));
      }
    }
  }

  void _updatePreview(String peer, _InboxEntry entry, InboxPreview? preview) {
    if (_disposed || _entries[peer] != entry) return;
    if (entry.preview?.id == preview?.id) {
      if (entry.needsCount) unawaited(_count(entry));
      return;
    }
    final newest = entry.newestSeen;
    entry.preview = preview;
    if (preview != null && (newest == null || preview.time.compareTo(newest) > 0)) {
      entry.newestSeen = preview.time;
    }
    if (preview == null) {
      entry.unread = 0;
      entry.generation++;
      entry.needsCount = false;
    }
    notifyListeners();
    unawaited(_count(entry));
    if (preview != null &&
        (newest == null || preview.time.compareTo(newest) > 0) &&
        preview.senderUid != _data.uid &&
        preview.time.compareTo(_startedAt) > 0 &&
        activePeer != peer &&
        _notificationsEnabled) {
      _onIncomingSound?.call(preview);
      _onIncoming(preview);
    }
  }

  Future<void> _count(_InboxEntry entry) async {
    if (!_readMarkersLoaded || entry.preview == null) return;
    final generation = ++entry.generation;
    entry.needsCount = false;
    try {
      final unread = await _data.countInboxUnread(entry.chatId, _through[entry.chatId]);
      if (!_disposed && _entries.containsValue(entry) &&
          generation == entry.generation && entry.unread != unread) {
        entry.unread = unread;
        notifyListeners();
      }
    } on FirebaseException {
      if (generation == entry.generation) entry.needsCount = true;
    }
  }

  void _onError(Object error) {
    if (!_disposed && _allowed && error is FirebaseException &&
        error.code == 'permission-denied') {
      _allowed = false;
      _disconnect();
      notifyListeners();
    }
  }

  void _disconnect() {
    unawaited(_threads?.cancel());
    unawaited(_reads?.cancel());
    _threads = null;
    _reads = null;
    for (final entry in _entries.values) {
      unawaited(entry.subscription?.cancel());
    }
    _entries.clear();
    _through = {};
    _readMarkersLoaded = false;
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_access.cancel());
    unawaited(_settings.cancel());
    _disconnect();
    super.dispose();
  }
}

class _InboxEntry {
  _InboxEntry(this.chatId);

  final String chatId;
  StreamSubscription<InboxPreview?>? subscription;
  InboxPreview? preview;
  Timestamp? newestSeen;
  Timestamp? deletedAt;
  int unread = 0;
  int generation = 0;
  bool needsCount = false;
}
