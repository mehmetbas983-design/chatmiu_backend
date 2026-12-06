import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:material_ui/material_ui.dart';

import 'chatmiu_admin.dart';
import 'chatmiu_support.dart';
import 'demo_block_list.dart';
import 'demo_report_store.dart';

typedef _Document = QueryDocumentSnapshot<Map<String, dynamic>>;
typedef _Query = QuerySnapshot<Map<String, dynamic>>;

const _statuses = {
  'pending': 'Beklemede',
  'reviewed': 'İncelendi',
  'resolved': 'Sonuçlandırıldı',
};

const _actions = {
  'warning': 'Uyarı Ver',
  'suspension': 'Askıya Al',
  'restore': 'Askıyı Kaldır',
};

class AdminPanel extends StatefulWidget {
  const AdminPanel({super.key, required this.auth, required this.firestore});

  final FirebaseAuth auth;
  final FirebaseFirestore firestore;

  @override
  State<AdminPanel> createState() => _AdminPanelState();
}

class _AdminPanelState extends State<AdminPanel> {
  late final _authorized = widget.auth.idTokenChanges().asyncMap((user) async {
    return (await user?.getIdTokenResult())?.claims?['admin'] == true;
  });
  late final _users = widget.firestore.collection('users');
  late final _audit = widget.firestore.collection('adminAudit');
  late final _accounts = widget.firestore.collection('accountModeration');
  late final _liveReports = widget.firestore.collection('liveDemoReports')
      .orderBy('createdAt', descending: true).snapshots();
  late final _userChanges = _users.snapshots();
  late final _auditChanges = _audit.orderBy('createdAt', descending: true).snapshots();
  late final _accountChanges = _accounts.snapshots();
  bool _saving = false;

  Future<void> _save(
    String kind,
    String uid, {
    String? contact,
    String? status,
  }) async {
    final admin = widget.auth.currentUser;
    if (admin == null || _saving) return;

    setState(() => _saving = true);
    final entry = _audit.doc();
    final data = {
      'kind': kind,
      'targetUid': uid,
      'actorUid': admin.uid,
      'createdAt': FieldValue.serverTimestamp(),
      'contact': ?contact,
      'status': ?status,
    };

    try {
      if (kind == 'reportStatus' || kind == 'liveReportStatus') {
        await entry.set(data);
      } else {
        final account = _accounts.doc(uid);
        await widget.firestore.runTransaction((transaction) async {
          final previous = await transaction.get(account);
          transaction.set(entry, data);
          transaction.set(account, {
            'suspended': kind == 'suspension' ||
                kind == 'warning' && previous.data()?['suspended'] == true,
            'lastAction': kind,
            'auditId': entry.id,
          });
        });
      }
      if (mounted) _notify('Yönetici işlemi kaydedildi.');
    } on FirebaseException {
      if (mounted) _notify('Yönetici işlemi kaydedilemedi.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _notify(String message) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: const Color(0xFF241438),
        title: const Text('Yönetici Paneli'),
        actions: [
          IconButton(
            tooltip: 'Yönetici Oturumunu Kapat',
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(Icons.logout),
          ),
        ],
      ),
      body: StreamBuilder<bool>(
        stream: _authorized,
        builder: (context, auth) {
          if (auth.hasError || auth.data == false) {
            return const Center(child: Text('Yönetici erişimi reddedildi.'));
          }
          if (!auth.hasData) return const Center(child: CircularProgressIndicator());
          return _read(_userChanges, (users) {
            return _read(_auditChanges, (audit) {
              return _read(_accountChanges, (accounts) {
                return _read(_liveReports, (reports) =>
                    _dashboard(users, audit, accounts, reports));
              });
            });
          });
        },
      ),
    );
  }

  Widget _read(Stream<_Query> stream, Widget Function(List<_Document>) builder) {
    return StreamBuilder<_Query>(
      stream: stream,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return const Center(child: Text('Panel verileri alınamadı.'));
        }
        final data = snapshot.data;
        if (data == null) return const Center(child: CircularProgressIndicator());
        return builder(data.docs);
      },
    );
  }

  Widget _dashboard(
    List<_Document> users,
    List<_Document> audit,
    List<_Document> accounts,
    List<_Document> liveReports,
  ) {
    final statusByReport = <(String, String, String), String>{};
    for (final entry in audit) {
      final data = entry.data();
      final kind = data['kind'];
      if (kind == 'reportStatus' || kind == 'liveReportStatus') {
        statusByReport.putIfAbsent(
          (kind as String, data['targetUid'] as String, data['contact'] as String),
          () => data['status'] as String,
        );
      }
    }
    final suspended = {
      for (final account in accounts)
        if (account.data()['suspended'] == true) account.id,
    };
    final names = {
      for (final user in users)
        user.id: user.data()['username'] is String
            ? user.data()['username'] as String
            : user.id,
    };

    final reports = [
      for (final user in users)
        if (user.data()['demoReports'] case final Map data)
          for (final contact in DemoContact.values)
            if (data[contact.name] case final Map report)
              (uid: user.id, contact: contact, report: report),
    ];

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          color: const Color(0xFF241C40),
          child: ListTile(
            leading: const Icon(Icons.people_outline),
            title: Text('Toplam test kullanıcı sayısı: ${users.length}'),
          ),
        ),
        const SizedBox(height: 16),
        if (supportEnabled)
          ListTile(
            leading: const Icon(Icons.support_agent),
            title: const Text('Destek Talepleri'),
            onTap: () async {
              final user = widget.auth.currentUser;
              final claims = (await user?.getIdTokenResult())?.claims;
              if (!mounted || user == null || widget.auth.currentUser?.uid != user.uid) return;
              if (claims?['supportAgent'] != true || claims?['admin'] != true) {
                _notify('Destek görevlisi yetkisi gerekli.');
                return;
              }
              Navigator.of(context).push<void>(MaterialPageRoute(
                builder: (_) => ChatmiuSupport(db: widget.firestore, uid: user.uid, staff: true),
              ));
            },
          ),
        ChatmiuAdminOverview(firestore: widget.firestore),
        const SizedBox(height: 16),
        const Text('Demo Şikâyetleri'),
        if (reports.isEmpty) const ListTile(title: Text('Henüz şikâyet yok.')),
        for (final item in reports)
          _report(
            item.uid,
            names[item.uid]!,
            item.contact.name,
            item.contact.label,
            item.report,
            statusByReport[('reportStatus', item.uid, item.contact.name)] ?? 'pending',
          ),
        const SizedBox(height: 16),
        const Text('Sohbet Şikâyetleri'),
        if (liveReports.isEmpty) const ListTile(title: Text('Henüz şikâyet yok.')),
        for (final report in liveReports)
          _liveReport(report, names, statusByReport),
        const SizedBox(height: 16),
        const Text('Test Hesapları'),
        for (final user in users)
          ListTile(
            title: Text(names[user.id]!),
            subtitle: Text(suspended.contains(user.id) ? 'Askıda' : 'Etkin'),
            trailing: PopupMenuButton<String>(
              enabled: !_saving && user.id != widget.auth.currentUser?.uid,
              tooltip: 'Hesap işlemleri',
              onSelected: (action) => _save(action, user.id),
              itemBuilder: (_) => [
                const PopupMenuItem(value: 'warning', child: Text('Uyarı Ver')),
                if (suspended.contains(user.id))
                  const PopupMenuItem(value: 'restore', child: Text('Askıyı Kaldır'))
                else
                  const PopupMenuItem(value: 'suspension', child: Text('Askıya Al')),
              ],
            ),
          ),
        const SizedBox(height: 16),
        const Text('Yönetici İşlem Geçmişi'),
        if (audit.isEmpty) const ListTile(title: Text('Henüz işlem yok.')),
        for (final entry in audit)
          ListTile(
            title: Text(_auditLabel(entry.data(), names)),
            subtitle: Text(
              '${names[entry.data()['targetUid']] ?? entry.data()['targetUid']} • '
              '${_date(entry.data()['createdAt'])}\n'
              'Yönetici: ${entry.data()['actorUid']}',
            ),
          ),
      ],
    );
  }

  Widget _liveReport(
    _Document document,
    Map<String, String> names,
    Map<(String, String, String), String> statuses,
  ) {
    final report = document.data();
    final uid = document.id.split('_').first;
    final peer = report['peerUid'] as String;
    const kind = 'liveReportStatus';
    return _report(
      uid,
      names[uid] ?? uid,
      peer,
      names[peer] ?? peer,
      report,
      statuses[(kind, uid, peer)] ?? 'pending',
      kind: kind,
    );
  }

  Widget _report(
    String uid,
    String reporter,
    String contact,
    String label,
    Map report,
    String status, {
    String kind = 'reportStatus',
  }) {
    final reason = DemoReportReason.values
        .where((item) => item.name == report['reason'])
        .firstOrNull;
    return Card(
      color: const Color(0xFF241C40),
      child: ListTile(
        title: Text('$label • ${reason?.label ?? 'Belirtilmemiş'}'),
        subtitle: Text(
          'Bildiren: $reporter\n'
          '${report['description'] ?? 'Açıklama yok.'}\n'
          '${_date(report['createdAt'])}',
        ),
        trailing: DropdownButton<String>(
          value: status,
          onChanged: _saving
              ? null
              : (next) {
                  if (next == null || next == status) return;
                  _save(kind, uid, contact: contact, status: next);
                },
          items: [
            for (final entry in _statuses.entries)
              DropdownMenuItem(value: entry.key, child: Text(entry.value)),
          ],
        ),
      ),
    );
  }

  String _auditLabel(Map<String, dynamic> data, Map<String, String> names) {
    final kind = data['kind'];
    if (kind == 'liveReportStatus') {
      final peer = data['contact'] as String;
      return '${names[peer] ?? peer} • ${_statuses[data['status']]}';
    }
    if (kind == 'reportStatus') {
      final contact = DemoContact.values.byName(data['contact'] as String);
      return '${contact.label} • ${_statuses[data['status']]}';
    }
    return _actions[kind] ?? 'Hesap işlemi';
  }

  String _date(Object? value) {
    if (value is! Timestamp) return 'Tarih bekleniyor';
    final date = value.toDate().toLocal();
    final locale = MaterialLocalizations.of(context);
    return '${locale.formatCompactDate(date)} '
        '${locale.formatTimeOfDay(TimeOfDay.fromDateTime(date))}';
  }
}
