import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/app_theme.dart';
import '../../core/network/network_info.dart';
import '../../core/network/probes.dart';
import '../../domain/diagnostics/diagnoser.dart';
import '../../domain/diagnostics/diagnostics_runner.dart';
import '../../domain/diagnostics/models.dart';
import '../../domain/diagnostics/report_text.dart';
import '../widgets.dart';

class DiagnosePage extends StatefulWidget {
  final NetworkInfo network;
  const DiagnosePage({super.key, required this.network});
  @override
  State<DiagnosePage> createState() => _DiagnosePageState();
}

class _DiagnosePageState extends State<DiagnosePage> {
  Snapshot? _snapshot;
  List<Finding> _findings = const [];
  bool _running = false;
  String _step = '';
  double _progress = 0;
  final _host = TextEditingController();
  final _port = TextEditingController(text: '443');
  String? _portResult;
  bool _checkingPort = false;

  @override
  void dispose() {
    _host.dispose();
    _port.dispose();
    super.dispose();
  }

  Future<void> _run() async {
    if (_running) return;
    setState(() { _running = true; _progress = 0; });
    try {
      final snapshot = await const DiagnosticsRunner().run(onProgress: (s, p) {
        if (mounted) setState(() { _step = s; _progress = p; });
      });
      if (!mounted) return;
      setState(() { _snapshot = snapshot; _findings = diagnose(snapshot); });
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('عیب‌یابی کامل نشد: $e')));
    } finally {
      if (mounted) setState(() => _running = false);
    }
  }

  Future<void> _checkPort() async {
    final host = _host.text.trim();
    final port = int.tryParse(_port.text.trim()) ?? 0;
    if (host.isEmpty || port < 1 || port > 65535) {
      setState(() => _portResult = 'نشانی و پورت معتبر وارد کن.');
      return;
    }
    setState(() { _checkingPort = true; _portResult = null; });
    final ms = await tcpConnectMs(host, port);
    if (!mounted) return;
    setState(() {
      _checkingPort = false;
      _portResult = ms == null ? 'اتصال TCP به $host:$port برقرار نشد.' : 'اتصال TCP به $host:$port در $ms ms برقرار شد.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = _snapshot;
    final n = widget.network;
    return SafeArea(
      child: ListView(padding: const EdgeInsets.fromLTRB(20, 22, 20, 30), children: [
        const PageTitle('عیب‌یابی', 'اتصال همین لحظه را مرحله‌به‌مرحله بررسی می‌کند و علت احتمالی و راه‌حل می‌دهد.'),
        Panel(
          child: Column(children: [
            Text(n.vpn ? '${n.connectionLabel} + VPN' : n.connectionLabel, style: const TextStyle(fontWeight: FontWeight.w800)),
            const SizedBox(height: 14),
            if (_running) ...[
              LinearProgressIndicator(value: _progress, minHeight: 8, borderRadius: BorderRadius.circular(8)),
              const SizedBox(height: 10),
              Text(_step, style: TextStyle(color: AppTheme.muted(context), fontSize: 12)),
            ] else
              SizedBox(width: double.infinity, height: 52, child: FilledButton.icon(onPressed: _run, icon: const Icon(Icons.troubleshoot_rounded), label: Text(s == null ? 'شروع عیب‌یابی' : 'بررسی دوباره'))),
          ]),
        ),
        if (s != null) ...[
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text('نتیجه ساعت ${TimeOfDay.fromDateTime(s.takenAt).format(context)}', style: TextStyle(color: AppTheme.muted(context), fontSize: 11)),
          ),
          ..._findings.map(_findingCard),
          if (s.sites.isNotEmpty) ...[
            _sites('سایت‌های داخلی', s.group(TargetGroup.domestic)),
            _sites('مسیر بین‌المللی', s.group(TargetGroup.international)),
            _sites('سرویس‌های پرکاربرد', s.group(TargetGroup.restricted)),
            Panel(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('مشخصات اتصال', style: TextStyle(fontWeight: FontWeight.w800)),
                const SizedBox(height: 8),
                for (final (label, value) in connectionRows(s)) InfoRow(label, value),
              ]),
            ),
          ],
          OutlinedButton.icon(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: buildReport(s, _findings)));
              if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('گزارش کپی شد (شامل IP عمومی تو است).')));
            },
            icon: const Icon(Icons.copy_all_rounded),
            label: const Text('کپی گزارش کامل'),
          ),
          const SizedBox(height: 12),
        ],
        Panel(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('تست مقصد و پورت دلخواه', style: TextStyle(fontWeight: FontWeight.w800)),
            const SizedBox(height: 10),
            Row(children: [
              Expanded(child: TextField(controller: _host, textDirection: TextDirection.ltr, decoration: const InputDecoration(labelText: 'Host / IP'))),
              const SizedBox(width: 8),
              SizedBox(width: 88, child: TextField(controller: _port, textDirection: TextDirection.ltr, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Port'))),
            ]),
            const SizedBox(height: 10),
            FilledButton.tonal(onPressed: _checkingPort ? null : _checkPort, child: Text(_checkingPort ? 'در حال بررسی' : 'بررسی اتصال')),
            if (_portResult != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_portResult!, style: const TextStyle(fontSize: 12))),
          ]),
        ),
      ]),
    );
  }

  Widget _findingCard(Finding f) {
    final (color, icon) = switch (f.severity) {
      Severity.critical => (AppTheme.danger, Icons.error_rounded),
      Severity.warning => (AppTheme.warning, Icons.warning_amber_rounded),
      Severity.info => (AppTheme.primary, Icons.info_rounded),
      Severity.good => (AppTheme.success, Icons.check_circle_rounded),
    };
    return Panel(
      accent: color,
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(icon, color: color),
        const SizedBox(width: 10),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(f.title, style: const TextStyle(fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          Text(f.evidence, style: TextStyle(color: AppTheme.muted(context), fontSize: 11, height: 1.7)),
          for (final a in f.actions) Padding(padding: const EdgeInsets.only(top: 6), child: Text('• $a', style: const TextStyle(fontSize: 12, height: 1.7))),
        ])),
      ]),
    );
  }

  Widget _sites(String title, Iterable<SiteCheck> sites) => Panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('$title  (${sites.where((e) => e.ok).length}/${sites.length})', style: const TextStyle(fontWeight: FontWeight.w800)),
          const SizedBox(height: 6),
          for (final site in sites)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(children: [
                Icon(site.ok ? Icons.check_circle_rounded : Icons.cancel_rounded, size: 18, color: site.ok ? AppTheme.success : AppTheme.danger),
                const SizedBox(width: 8),
                Expanded(child: Text(site.name, style: const TextStyle(fontSize: 12))),
                Text(
                  site.ok ? 'DNS ${site.dnsMs} • TCP ${site.tcpMs} • TLS ${site.tlsMs} ms' : stageLabel(site.stage),
                  textDirection: site.ok ? TextDirection.ltr : TextDirection.rtl,
                  style: TextStyle(color: AppTheme.muted(context), fontSize: 10),
                ),
              ]),
            ),
        ]),
      );
}
