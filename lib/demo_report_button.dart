import 'package:firebase_core/firebase_core.dart';
import 'package:material_ui/material_ui.dart';

import 'demo_block_list.dart';
import 'demo_report_store.dart';

class DemoReportButton extends StatefulWidget {
  const DemoReportButton({
    super.key,
    required this.contact,
    this.reportStore,
    this.iconOnly = false,
  }) : liveLabel = null, liveSubmit = null;

  const DemoReportButton.live({
    super.key,
    required String label,
    required Future<bool> Function(DemoReportReason, String) submit,
  }) : contact = null, reportStore = null, iconOnly = true,
       liveLabel = label, liveSubmit = submit;

  final DemoContact? contact;
  final DemoReportStore? reportStore;
  final String? liveLabel;
  final Future<bool> Function(DemoReportReason, String)? liveSubmit;
  final bool iconOnly;

  @override
  State<DemoReportButton> createState() => _DemoReportButtonState();

  static void _showMessage(BuildContext context, String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  static Future<void> showReport(
    BuildContext context, {
    DemoContact? contact,
    DemoReportStore? reportStore,
    String? liveLabel,
    Future<bool> Function(DemoReportReason, String)? submit,
  }) async {
    final store = contact == null
        ? null
        : reportStore ?? DemoReportStore.forCurrentAccount();
    if (store == null && submit == null) {
      _showMessage(context, 'Rapor göndermek için giriş yapın.');
      return;
    }

    try {
      final report = await showDialog<(DemoReportReason, String)>(
        context: context,
        builder: (_) => _ReportDialog(label: liveLabel ?? contact!.label),
      );
      if (!context.mounted || report == null) return;

      final sent = submit == null
          ? await store!.submit(contact!, report.$1, description: report.$2)
          : await submit(report.$1, report.$2);
      if (context.mounted) {
        _showMessage(context, sent
            ? 'Şikâyetiniz kaydedildi.'
            : 'Bu kullanıcıyı daha önce raporladınız.');
      }
    } on FirebaseException {
      if (context.mounted) {
        _showMessage(context, 'Şikâyet kaydedilemedi. Tekrar deneyin.');
      }
    }
  }
}

class _DemoReportButtonState extends State<DemoReportButton> {
  bool _busy = false;

  Future<void> _report() async {
    setState(() => _busy = true);
    try {
      await DemoReportButton.showReport(
        context,
        contact: widget.contact,
        reportStore: widget.reportStore,
        liveLabel: widget.liveLabel,
        submit: widget.liveSubmit,
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final onPressed = _busy ? null : _report;
    if (widget.iconOnly) {
      return IconButton(
        tooltip: widget.liveSubmit == null ? 'Raporla' : 'Şikayet Et',
        icon: const Icon(Icons.flag_outlined),
        onPressed: onPressed,
      );
    }
    return OutlinedButton(onPressed: onPressed, child: const Text('Raporla'));
  }
}

class _ReportDialog extends StatefulWidget {
  const _ReportDialog({required this.label});

  final String label;

  @override
  State<_ReportDialog> createState() => _ReportDialogState();
}

class _ReportDialogState extends State<_ReportDialog> {
  DemoReportReason? _reason;
  final _description = TextEditingController();

  @override
  void dispose() {
    _description.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reason = _reason;
    return AlertDialog(
      title: Text('${widget.label} adlı kullanıcıyı raporla'),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DropdownButtonFormField<DemoReportReason>(
            decoration: const InputDecoration(labelText: 'Şikâyet nedeni'),
            items: [
              for (final reason in DemoReportReason.values)
                DropdownMenuItem(value: reason, child: Text(reason.label)),
            ],
            onChanged: (reason) => setState(() => _reason = reason),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _description,
            decoration: const InputDecoration(labelText: 'Açıklama (isteğe bağlı)'),
            maxLines: 3,
            maxLength: 500,
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('İptal'),
        ),
        FilledButton(
          onPressed: reason == null
              ? null
              : () => Navigator.of(context).pop((reason, _description.text.trim())),
          child: const Text('Gönder'),
        ),
      ],
    );
  }
}
