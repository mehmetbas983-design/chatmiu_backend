import 'dart:async';
import 'dart:math' as math;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:material_ui/material_ui.dart';

import 'chatmiu_coin_icon.dart';
import 'chatmiu_theme.dart';

import 'chatmiu_data.dart';
import 'chatmiu_match_service.dart';
import 'chatmiu_environment.dart';
import 'chatmiu_device_preview.dart';
import 'chatmiu_match_video.dart';
import 'coin_purchase_page.dart';
import 'match_countries.dart';

class MatchPage extends StatefulWidget {
  const MatchPage({
    super.key,
    this.visible = true,
    this.canStart = true,
    this.previewBalance,
    this.onConversationChanged,
  });

  final bool visible;
  final bool canStart;
  final int? previewBalance;
  final ValueChanged<bool>? onConversationChanged;

  @override
  State<MatchPage> createState() => _MatchPageState();
}

class _MatchPageState extends State<MatchPage> {
  String _country = 'GLOBAL';
  int get _entryFee => _country == 'TR' || _country == 'GLOBAL' ? 5 : 10;
  late final _data = widget.previewBalance == null ? ChatmiuData.current() : null;
  late final _wallet = _data?.wallet();
  late final _profile = _data?.firestore
      .collection('users').doc(_data.uid).snapshots();
  Timer? _timer;
  Map<String, dynamic> _session = const {};
  String get _state => _session['state'] as String? ?? 'idle';
  bool get _isConversation => _state != 'closed' &&
      (_state == 'active' || _state == 'paused' || _session['mediaRoom'] is String);
  bool _requestInFlight = false;
  String? _error;
  int _generation = 0;

  int? _shownTopUpDeadline;
  bool _purchaseOpen = false;

  void _openPurchase() => unawaited(_showPurchase());

  Future<void> _showPurchase({int? deadline}) async {
    if (_purchaseOpen) return;
    _purchaseOpen = true;
    try {
      await Navigator.of(context).push<void>(MaterialPageRoute(
        builder: (_) => CoinPurchasePage(matchDeadline: deadline),
      ));
    } finally {
      _purchaseOpen = false;
    }
  }

  Future<void> _showGenderDialog() async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;
    final selected = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: const Color(0xFF2A1B35),
        title: const Text('Cinsiyet Seçimi', style: TextStyle(color: Colors.white)),
        content: const Text(
          'Eşleşmeye başlamak için cinsiyetinizi belirtmeniz gerekmektedir.',
          style: TextStyle(color: Colors.white70),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Vazgeç', style: TextStyle(color: Colors.white60)),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop('male'),
            child: const Text('Erkek'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop('female'),
            child: const Text('Kadın'),
          ),
        ],
      ),
    );
    if (selected != null && mounted) {
      await FirebaseFirestore.instance.collection('users').doc(uid).set({
        'declaredGender': selected,
      }, SetOptions(merge: true));
      if (mounted) unawaited(_start());
    }
  }

  Future<void> _start() async {
    if (!widget.canStart) return;
    if (mounted) setState(() => _error = null);
    await _update('join');
    if (mounted && _state == 'closed' && _error == null) {
      await _update('join');
    }
    if (!mounted || !['waiting', 'connecting', 'active', 'paused', 'reconnecting'].contains(_state)) return;
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (mounted) setState(() {});
      unawaited(_update('poll'));
    });
  }

  Future<void> _update(String action) async {
    if (_requestInFlight) return;
    final generation = _generation;
    setState(() {
      _requestInFlight = true;
      if (action == 'join') _error = null;
    });
    try {
      final result = await MatchService.request('/match', {
        'action': action,
        if (action == 'join') ...{'country': _country, 'mode': 'video'},
      });
      if (!mounted || generation != _generation) return;
      final wasInConversation = _isConversation;
      setState(() {
        _session = result;
        _error = result['reason'] == 'insufficient-coins'
            ? 'Süresinde jeton yüklenmediği için görüşme kapandı.' : null;
      });
      if (wasInConversation != _isConversation) {
        widget.onConversationChanged?.call(_isConversation);
      }
      final deadline = result['pauseUntil'];
      if (_state == 'paused' && result['needsCoins'] == true &&
          deadline is int && _shownTopUpDeadline != deadline) {
        _shownTopUpDeadline = deadline;
        unawaited(_showPurchase(deadline: deadline));
      }
      if (_state == 'closed') {
        _timer?.cancel();
        _timer = null;
      }
    } on MatchServiceError catch (error) {
      if (mounted && generation == _generation) {
        setState(() => _error = error.message);
        if (_state == 'closed' || _state == 'idle') {
          _timer?.cancel();
          _timer = null;
        }
        if (error.code == 'insufficient-coins') {
          await showDialog<void>(
            context: context,
            builder: (context) => AlertDialog(
              backgroundColor: const Color(0xFF2A1B35),
              title: const Text('Jeton bakiyeniz yetersiz', style: TextStyle(color: Colors.white)),
              content: Text(error.message, style: const TextStyle(color: Colors.white70)),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Vazgeç', style: TextStyle(color: Colors.white60)),
                ),
                FilledButton(
                  onPressed: () {
                    Navigator.of(context).pop();
                    _openPurchase();
                  },
                  child: const Text('Jeton Yükle'),
                ),
              ],
            ),
          );
        } else if (error.code == 'gender-required') {
          await _showGenderDialog();
        }
      }
    } catch (_) {
      if (mounted && generation == _generation) {
        setState(() => _error = 'Eşleşme servisine bağlanılamadı.');
        _timer?.cancel();
        _timer = null;
      }
    } finally {
      if (mounted) setState(() => _requestInFlight = false);
    }
  }

  void _leave({bool notifyParent = true}) {
    final wasInConversation = _isConversation;
    _generation++;
    _timer?.cancel();
    _timer = null;
    unawaited(_closeSession());
    setState(() {
      _session = const {};
      _error = null;
    });
    if (notifyParent && wasInConversation) {
      widget.onConversationChanged?.call(false);
    }
  }

  Future<void> _closeSession() async {
    try {
      await MatchService.request('/match', {'action': 'leave'});
    } catch (_) {
      // A disconnected local client loses its server lease automatically.
    }
  }

  @override
  void didUpdateWidget(covariant MatchPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.visible && oldWidget.visible &&
        (_requestInFlight || ['waiting', 'connecting', 'active', 'paused', 'reconnecting'].contains(_state))) {
      _leave(notifyParent: false);
    }
  }

  @override
  void dispose() {
    final hadTimer = _timer != null;
    _timer?.cancel();
    _timer = null;
    if (hadTimer || _requestInFlight) unawaited(_closeSession());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_isConversation) {
      return PopScope(
        canPop: !widget.visible,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop && widget.visible) _leave();
        },
        child: ColoredBox(
          color: const Color(0xFF101015),
          child: SafeArea(child: _conversation()),
        ),
      );
    }
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [ChatmiuTheme.background, Color(0xFF2A1B35), Color(0xFF352039)],
        ),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Positioned.fill(child: _PurpleLights(animate: widget.visible)),
          SafeArea(
            top: false,
            minimum: const EdgeInsets.fromLTRB(20, 16, 20, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(child: Align(alignment: Alignment.centerLeft, child: _countryButton())),
                    const SizedBox(width: 8),
                    _balance(),
                  ],
                ),
                Expanded(
                  child: _landing(),
                ),
                Align(alignment: Alignment.bottomRight, child: _ratePanel()),
              ],
            ),
          ),
          Positioned(
            bottom: 90,
            right: 20,
            child: _ticketBadge(),
          ),
        ],
      ),
    );
  }

  Widget _ticketBadge() => StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
    stream: _wallet,
    builder: (context, snapshot) {
      final fields = snapshot.data?.data();
      final tickets = fields?['tickets'] as int? ?? 0;
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: const Color(0xCC352039),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: const Color(0xFFC7A0FA)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('🎟️', style: TextStyle(fontSize: 16)),
            const SizedBox(width: 6),
            Text(
              '$tickets bilet',
              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13),
            ),
          ],
        ),
      );
    },
  );

  Future<void> _pickCountry() async {
    final selected = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF452568),
      builder: (_) => MatchCountryPicker(selected: _country),
    );
    if (mounted && selected != null) setState(() => _country = selected);
  }

  Widget _countryButton() {
    final canChange = !_requestInFlight && (_state == 'idle' || _state == 'closed');
    return TextButton(
      onPressed: canChange ? _pickCountry : null,
      style: TextButton.styleFrom(
        foregroundColor: const Color(0xFFF9E7FF),
        backgroundColor: const Color(0x25DFC2FF),
        disabledForegroundColor: const Color(0xFFD4B7DF),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          countryFlag(_country),
          const SizedBox(width: 6),
          Flexible(child: Text(matchCountries[_country]!, overflow: TextOverflow.ellipsis, maxLines: 1)),
          const Icon(Icons.expand_more, size: 16),
        ],
      ),
    );
  }

  Widget _ratePanel() => DecoratedBox(
    decoration: BoxDecoration(
      gradient: const LinearGradient(colors: [Color(0x59C7A0FA), Color(0x35B78AFF)]),
      borderRadius: BorderRadius.circular(15),
      border: Border.all(color: const Color(0x59E8CBFF)),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      child: Wrap(
        spacing: 12,
        runSpacing: 5,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          const ChatmiuCoinIcon(size: 16),
          if (ChatmiuEnvironment.cloud) ...[
            const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('Eşleşme: 5 jeton', style: _rateStyle),
                Text('Görüntülü görüşme: Dakika başına 20 jeton', style: _rateStyle),
              ],
            ),
          ] else ...[
            Text('Eşleşme: $_entryFee coin', style: _rateStyle),
            const Text('Görüşme: 20 coin/dakika', style: _rateStyle),
          ],
        ],
      ),
    ),
  );

  static const _rateStyle = TextStyle(
    color: Color(0xFFF6E9FF), fontSize: 12, fontWeight: FontWeight.w700,
  );

  Widget _balance() => StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
    stream: _wallet,
    builder: (context, snapshot) {
      final fields = snapshot.data?.data();
      final available = widget.previewBalance != null ||
          (_wallet != null && snapshot.hasData && !snapshot.hasError);
      final total = widget.previewBalance ??
          ((fields?['bonus'] as int? ?? 0) + (fields?['purchased'] as int? ?? 0));
      return Material(
        color: const Color(0x3DFFFFFF),
        borderRadius: BorderRadius.circular(26),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextButton.icon(
              onPressed: _openPurchase,
              icon: const ChatmiuCoinIcon(),
              label: Text(available ? '$total coin' : 'Coin bakiyesi',
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
            ),
            IconButton(
              onPressed: _openPurchase,
              icon: const Icon(Icons.add_circle_outline, color: Color(0xFFFFDEA3)),
              tooltip: 'Coin Satın Al',
            ),
          ],
        ),
      );
    },
  );

  Widget _landing() {
    final waiting = _state == 'waiting' || _state == 'connecting';
    final searching = waiting || _requestInFlight;
    return Center(
      key: const ValueKey('match-landing'),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              decoration: BoxDecoration(
                color: const Color(0x33B78AFF),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: const Color(0x55E8CBFF)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: const BoxDecoration(
                      color: Color(0xFFFFDBA4),
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 8),
                  const Text(
                    'CANLI GÖRÜNTÜLÜ EŞLEŞME',
                    style: TextStyle(
                      color: Color(0xFFF9E7FF),
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.2,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Text(
              searching ? 'Eşleşme aranıyor...' : 'Yeni bir sohbet',
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 28,
                fontWeight: FontWeight.w900,
                letterSpacing: 0.3,
                height: 1.2,
              ),
            ),
            const SizedBox(height: 28),
            _RoundMatchButton(
              animate: widget.visible,
              searching: searching,
              onPressed: waiting
                  ? _leave
                  : (widget.canStart && !_requestInFlight ? _start : null),
              text: waiting ? 'İptal Et' : searching ? 'Aranıyor…' : 'Eşleşmeyi Başlat',
            ),
            if (!searching && ChatmiuEnvironment.cloud && _profile != null)
              StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
                stream: _profile,
                builder: (context, snapshot) {
                  if (snapshot.hasError ||
                      snapshot.data?.data()?['declaredGender'] != 'female') {
                    return const SizedBox.shrink();
                  }
                  return const Padding(
                    padding: EdgeInsets.only(top: 12),
                    child: Text(
                      'Sınırsız eşleşme',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Color(0xFFDCCAFF),
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  );
                },
              ),
            if (!searching && !widget.canStart)
              const Padding(
                padding: EdgeInsets.only(top: 14),
                child: Text(
                  'Eşleşmeyi başlatmak için bağlantının geri gelmesi bekleniyor.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white),
                ),
              ),
            if (!searching)
              Padding(
                padding: const EdgeInsets.only(top: 16),
                child: TextButton(
                  onPressed: () => Navigator.of(context).push<void>(MaterialPageRoute(
                    builder: (_) => const ChatmiuDevicePreview(),
                  )),
                  child: const Text('Kamera ve mikrofonu test et', style: TextStyle(color: Color(0xFFDCCAFF))),
                ),
              ),
            if (_state == 'closed') const Padding(
              padding: EdgeInsets.only(top: 14),
              child: Text('Görüşme kapandı.', style: TextStyle(color: Colors.white)),
            ),
            if (_error case final error?) Padding(
              padding: EdgeInsets.only(top: 14),
              child: Text(error, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _conversation() {
    final paused = _state == 'paused';
    final remaining = ((_session['pauseUntil'] as int? ?? 0) - DateTime.now().millisecondsSinceEpoch)
        .clamp(0, 15000);
    final videoRoom = _session['mediaRoom'];
    if (videoRoom is String && !paused) {
      return MatchVideo(
        key: ValueKey(videoRoom),
        roomId: videoRoom,
        end: () => _leave(),
        sessionError: _error,
      );
    }
    return Column(
      key: const ValueKey('match-conversation'),
      children: [
        ListTile(
          title: Text(paused ? 'Görüşme duraklatıldı' : _state == 'active'
              ? 'Görüntülü görüşme aktif' : 'Görüntülü arama bağlanıyor…',
            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
          trailing: IconButton.filled(
            onPressed: _leave,
            tooltip: 'Görüşmeyi bitir',
            style: IconButton.styleFrom(backgroundColor: const Color(0xFFC92242)),
            icon: const Icon(Icons.call_end_rounded, color: Colors.white),
          ),
        ),
        if (paused)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(
              children: [
                Text('${(remaining / 1000).ceil()} sn',
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 22)),
                if (_session['needsCoins'] == true)
                  FilledButton(
                    onPressed: () => unawaited(_showPurchase(
                      deadline: _session['pauseUntil'] as int?,
                    )),
                    child: const Text('Jeton Yükle'),
                  )
                else
                  const Text('Karşı tarafın coin yüklemesi bekleniyor.',
                    style: TextStyle(color: Colors.white)),
              ],
            ),
          ),
        if (_error case final error?) Text(error, style: const TextStyle(color: Colors.white)),
        const Expanded(
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircularProgressIndicator(color: Colors.white),
                  SizedBox(height: 16),
                  Text('Görüntülü arama için eşleşme kuruluyor...', style: TextStyle(color: Colors.white70)),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _RoundMatchButton extends StatefulWidget {
  const _RoundMatchButton({
    required this.animate, required this.searching, required this.onPressed, required this.text,
  });

  final bool animate;
  final bool searching;
  final VoidCallback? onPressed;
  final String text;

  @override
  State<_RoundMatchButton> createState() => _RoundMatchButtonState();
}

class _RoundMatchButtonState extends State<_RoundMatchButton> with SingleTickerProviderStateMixin {
  late final _motion = AnimationController(vsync: this);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncMotion();
  }

  @override
  void didUpdateWidget(covariant _RoundMatchButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.searching != widget.searching) _motion.stop();
    _syncMotion();
  }

  void _syncMotion() {
    if (!widget.animate || MediaQuery.disableAnimationsOf(context) ||
        !TickerMode.valuesOf(context).enabled) {
      _motion.stop();
    } else if (!_motion.isAnimating) {
      _motion.repeat(period: Duration(seconds: widget.searching ? 4 : 12));
    }
  }

  @override
  void dispose() {
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: 228,
    child: Stack(
      alignment: Alignment.center,
      children: [
        Positioned.fill(
          child: IgnorePointer(
            child: RepaintBoundary(
              child: CustomPaint(painter: _MatchRings(_motion, widget.searching)),
            ),
          ),
        ),
        SizedBox.square(
          dimension: 158,
          child: Material(
            key: const ValueKey('round-match-button'),
            color: Colors.transparent,
            shape: const CircleBorder(side: BorderSide(color: Color(0xB7EDCCFF))),
            clipBehavior: Clip.antiAlias,
            child: Ink(
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  center: Alignment(-.45, -.66),
                  radius: 1.18,
                  colors: [ChatmiuTheme.purple, Color(0xFF9E1D8F), Color(0xFF5C205C)],
                ),
              ),
              child: Semantics(
                button: true,
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: widget.onPressed,
                  child: Center(
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 200),
                      child: Padding(
                        key: ValueKey(widget.text),
                        padding: const EdgeInsets.symmetric(horizontal: 13),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(widget.searching ? Icons.radar : Icons.shuffle_rounded,
                              color: const Color(0xFFF0D5FF), size: 28),
                            const SizedBox(height: 7),
                            Text(widget.text, textAlign: TextAlign.center, style: const TextStyle(
                              color: Colors.white, fontWeight: FontWeight.w800, fontSize: 17,
                            )),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    ),
  );
}

class _MatchRings extends CustomPainter {
  _MatchRings(this.motion, this.searching) : super(repaint: motion);

  final Animation<double> motion;
  final bool searching;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final angle = motion.value * math.pi * 2;
    final pulse = (1 - math.cos(angle * 2)) / 2;
    final ring = Paint()..style = PaintingStyle.stroke..strokeCap = StrokeCap.round;
    canvas.drawCircle(center, 86 + 4 * pulse, ring
      ..color = const Color(0x475D387E)
      ..strokeWidth = 9);
    canvas.drawCircle(center, 86 + 4 * pulse, ring
      ..color = const Color(0x76D5A0FF)
      ..strokeWidth = 1.2);
    canvas.drawCircle(center, 102 + 4 * pulse, ring
      ..color = const Color(0x409F68DD)
      ..strokeWidth = 1);
    canvas.drawArc(Rect.fromCircle(center: center, radius: 86 + 4 * pulse),
      angle, searching ? 1.9 : 1.18, false, ring
      ..color = const Color(0xFFF1BAFF)
      ..strokeWidth = 2.5);
    canvas.drawArc(Rect.fromCircle(center: center, radius: 102 + 4 * pulse),
      -angle + math.pi, 1.02, false, ring
      ..color = const Color(0xC6B879FD)
      ..strokeWidth = 2);
  }

  @override
  bool shouldRepaint(_MatchRings previous) =>
      previous.motion != motion || previous.searching != searching;
}

class _PurpleLights extends StatefulWidget {
  const _PurpleLights({required this.animate});
  final bool animate;

  @override
  State<_PurpleLights> createState() => _PurpleLightsState();
}

class _PurpleLightsState extends State<_PurpleLights> with SingleTickerProviderStateMixin {
  late final _animation = AnimationController(
    vsync: this, duration: const Duration(seconds: 7),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(covariant _PurpleLights oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  void _sync() {
    if (widget.animate && TickerMode.valuesOf(context).enabled && !MediaQuery.disableAnimationsOf(context)) {
      if (!_animation.isAnimating) _animation.repeat(reverse: true);
    } else {
      _animation.stop();
    }
  }

  @override
  void dispose() {
    _animation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: CustomPaint(painter: _LightPainter(_animation)),
  );
}

class _LightPainter extends CustomPainter {
  _LightPainter(this.animation) : super(repaint: animation);
  final Animation<double> animation;

  @override
  void paint(Canvas canvas, Size size) {
    final progress = Curves.easeInOut.transform(animation.value);
    for (final (center, color, radius) in [
      (Offset(size.width * (.20 + .13 * progress), size.height * .27),
        const Color(0x61AF64F0), size.width * .60),
      (Offset(size.width * .83, size.height * (.69 - .15 * progress)),
        const Color(0x526C4AC5), size.width * .68),
    ]) {
      final paint = Paint()..shader = RadialGradient(colors: [
        color, color.withValues(alpha: 0),
      ]).createShader(Rect.fromCircle(center: center, radius: radius));
      canvas.drawCircle(center, radius, paint);
    }

    // Twinkling Starfield / Sparkles with varying phase and pulse
    final starPaint = Paint()..style = PaintingStyle.fill;
    final stars = [
      (0.15, 0.22, 2.2, 0.0),
      (0.82, 0.18, 1.6, 1.5),
      (0.28, 0.55, 2.4, 3.0),
      (0.75, 0.45, 1.8, 4.5),
      (0.50, 0.15, 2.8, 2.0),
      (0.12, 0.78, 1.7, 5.2),
      (0.88, 0.82, 2.2, 1.0),
      (0.40, 0.85, 1.5, 3.8),
      (0.65, 0.32, 2.3, 2.5),
      (0.22, 0.40, 1.9, 0.8),
      (0.55, 0.65, 2.0, 4.1),
      (0.85, 0.48, 1.6, 2.2),
    ];

    for (final (dx, dy, baseRadius, phase) in stars) {
      final twinkle = (math.sin((progress * math.pi * 4) + phase) + 1) / 2;
      final radius = baseRadius * (0.6 + 0.5 * twinkle);
      final alpha = (0.35 + 0.65 * twinkle).clamp(0.0, 1.0);

      starPaint.color = Color.fromRGBO(249, 231, 255, alpha);
      canvas.drawCircle(Offset(size.width * dx, size.height * dy), radius, starPaint);

      if (baseRadius >= 2.0) {
        final glowPaint = Paint()
          ..color = Color.fromRGBO(241, 186, 255, alpha * 0.45)
          ..strokeWidth = 1.0
          ..strokeCap = StrokeCap.round;
        final center = Offset(size.width * dx, size.height * dy);
        final len = radius * 2.2 * twinkle;
        canvas.drawLine(center - Offset(len, 0), center + Offset(len, 0), glowPaint);
        canvas.drawLine(center - Offset(0, len), center + Offset(0, len), glowPaint);
      }
    }
  }

  @override
  bool shouldRepaint(_LightPainter previous) => previous.animation != animation;
}

class PhoneVerificationDialog extends StatefulWidget {
  const PhoneVerificationDialog({super.key});

  @override
  State<PhoneVerificationDialog> createState() => _PhoneVerificationDialogState();
}

class _PhoneVerificationDialogState extends State<PhoneVerificationDialog> {
  final _phoneController = TextEditingController(text: '+90');
  final _codeController = TextEditingController();
  bool _codeSent = false;
  bool _loading = false;
  String? _verificationId;
  int? _resendToken;
  String? _error;

  @override
  void dispose() {
    _phoneController.dispose();
    _codeController.dispose();
    super.dispose();
  }

  Future<void> _sendCode() async {
    final phone = _phoneController.text.trim();
    if (phone.length < 10) {
      setState(() => _error = 'Geçerli bir telefon numarası girin.');
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      await FirebaseAuth.instance.verifyPhoneNumber(
        phoneNumber: phone,
        timeout: const Duration(seconds: 60),
        forceResendingToken: _resendToken,
        verificationCompleted: (PhoneAuthCredential credential) async {
          await _onVerified(credential);
        },
        verificationFailed: (FirebaseAuthException e) {
          if (mounted) {
            setState(() {
              _loading = false;
              _error = 'SMS doğrulama başarısız: ${e.message ?? e.code}';
            });
          }
        },
        codeSent: (String verificationId, int? resendToken) {
          if (mounted) {
            setState(() {
              _loading = false;
              _codeSent = true;
              _verificationId = verificationId;
              _resendToken = resendToken;
            });
          }
        },
        codeAutoRetrievalTimeout: (String verificationId) {
          _verificationId = verificationId;
        },
      );
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = 'SMS gönderilemedi. Tekrar deneyin.';
        });
      }
    }
  }

  Future<void> _verifyCode() async {
    final code = _codeController.text.trim();
    if (code.length < 6 || _verificationId == null) {
      setState(() => _error = '6 haneli doğrulama kodunu girin.');
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final credential = PhoneAuthProvider.credential(
        verificationId: _verificationId!,
        smsCode: code,
      );
      await _onVerified(credential);
    } on FirebaseAuthException catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = 'Doğrulama kodu hatalı veya süresi dolmuş (${e.code}).';
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = 'Doğrulama başarısız. Lütfen tekrar deneyin.';
        });
      }
    }
  }

  Future<void> _onVerified(PhoneAuthCredential credential) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    try {
      try {
        await user.linkWithCredential(credential);
      } on FirebaseAuthException catch (e) {
        if (e.code == 'credential-already-in-use' || e.code == 'provider-already-linked') {
          // Phone credential already linked or in use
        } else {
          rethrow;
        }
      }

      await FirebaseFirestore.instance.collection('users').doc(user.uid).set({
        'phoneVerified': true,
        'phoneNumber': _phoneController.text.trim(),
        'phoneVerifiedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      if (mounted) {
        Navigator.of(context).pop(true);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = 'Hesap eşleştirilemedi. Lütfen tekrar deneyin.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: const Color(0xFF2A1B35),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: const Row(
        children: [
          Icon(Icons.security, color: Color(0xFFFFDEA3)),
          SizedBox(width: 10),
          Flexible(
            child: Text(
              'SMS ile Kimlik Doğrulama',
              style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Yasal sorumluluk ve topluluk güvenliği için görüşmeye başlamadan önce telefon numaranızı SMS ile doğrulamanız gerekmektedir.',
              style: TextStyle(color: Color(0xFFE3D3FF), fontSize: 13),
            ),
            const SizedBox(height: 16),
            if (!_codeSent) ...[
              TextField(
                controller: _phoneController,
                keyboardType: TextInputType.phone,
                style: const TextStyle(color: Colors.white),
                decoration: InputDecoration(
                  labelText: 'Telefon Numarası',
                  hintText: '+905xxxxxxxxx',
                  prefixIcon: const Icon(Icons.phone, color: Color(0xFFC7A0FA)),
                  filled: true,
                  fillColor: const Color(0x35FFFFFF),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                ),
              ),
            ] else ...[
              Text(
                '${_phoneController.text.trim()} numarasına gönderilen 6 haneli doğrulama kodunu girin:',
                style: const TextStyle(color: Colors.white70, fontSize: 13),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _codeController,
                keyboardType: TextInputType.number,
                maxLength: 6,
                style: const TextStyle(color: Colors.white, fontSize: 20, letterSpacing: 6),
                textAlign: TextAlign.center,
                decoration: InputDecoration(
                  hintText: '000000',
                  counterText: '',
                  filled: true,
                  fillColor: const Color(0x35FFFFFF),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                ),
              ),
            ],
            if (_error case final err?) ...[
              const SizedBox(height: 12),
              Text(err, style: const TextStyle(color: Color(0xFFFF8A8A), fontSize: 12), textAlign: TextAlign.center),
            ],
            if (_loading) ...[
              const SizedBox(height: 16),
              const CircularProgressIndicator(color: Color(0xFFC7A0FA)),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _loading ? null : () => Navigator.of(context).pop(false),
          child: const Text('İptal', style: TextStyle(color: Colors.white60)),
        ),
        FilledButton(
          onPressed: _loading ? null : (_codeSent ? _verifyCode : _sendCode),
          style: FilledButton.styleFrom(backgroundColor: const Color(0xFF9E1D8F)),
          child: Text(_codeSent ? 'Doğrula' : 'SMS Gönder'),
        ),
      ],
    );
  }
}
