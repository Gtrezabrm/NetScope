import 'package:flutter/material.dart';

import '../core/app_theme.dart';
import '../core/network/dns_probe.dart';
import '../core/network/probes.dart';
import '../core/network/socks5.dart';
import '../domain/diagnostics/diagnostics_runner.dart';
import '../domain/diagnostics/models.dart';
import '../domain/diagnostics/report_text.dart';
import 'widgets.dart';

/// Compares reaching each site directly and through a proxy/tunnel app that
/// exposes a local SOCKS5 port (for example a V2Ray client).
class ProxyPanel extends StatefulWidget {
  const ProxyPanel({super.key});
  @override
  State<ProxyPanel> createState() => _ProxyPanelState();
}

class _ProxyPanelState extends State<ProxyPanel> {
  final _port = TextEditingController(text: '10808');
  final _rows = <({String name, String direct, int? proxyMs})>[];
  bool _running = false;
  String? _error;

  @override
  void dispose() {
    _port.dispose();
    super.dispose();
  }

  Future<void> _run() async {
    final port = int.tryParse(_port.text.trim()) ?? 0;
    if (port < 1 || port > 65535) {
      setState(() => _error = 'پورت معتبر وارد کن.');
      return;
    }
    setState(() {
      _running = true;
      _error = null;
      _rows.clear();
    });
    final reachable = await tcpConnectMs('127.0.0.1', port);
    if (!mounted) return;
    if (reachable == null) {
      setState(() {
        _running = false;
        _error =
            'روی این پورت پراکسی محلی‌ای باز نیست. برنامه تونل را روشن کن و پورت SOCKS آن را وارد کن.';
      });
      return;
    }
    for (final t in diagnosticTargets.where(
      (t) => t.group != TargetGroup.domestic,
    )) {
      final direct = await checkSite(t.name, t.host, t.group);
      int? proxied;
      try {
        proxied = await tlsViaSocks5(t.host, proxyPort: port);
      } catch (_) {
        proxied = null;
      }
      if (!mounted) return;
      setState(
        () => _rows.add((
          name: t.name,
          direct: stageLabel(direct.stage),
          proxyMs: proxied,
        )),
      );
    }
    for (final server in const ['1.1.1.1', '8.8.8.8', '9.9.9.9']) {
      final direct = await probeDns(server);
      int? proxied;
      try {
        proxied = await dnsViaSocks5(server, proxyPort: port);
      } catch (_) {
        proxied = null;
      }
      if (!mounted) return;
      final directText = direct.latencyMs == null
          ? 'بی‌پاسخ'
          : 'پاسخ (${direct.latencyMs} ms)';
      setState(
        () => _rows.add((
          name: 'DNS $server',
          direct: directText,
          proxyMs: proxied,
        )),
      );
    }
    if (mounted) setState(() => _running = false);
  }

  @override
  Widget build(BuildContext context) => Panel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'مقایسه مستقیم و از داخل تونل',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 4),
        Text(
          'برای DNS، مستقیم با UDP و تونل با TCP سنجیده می‌شود. برنامه تونل خودت را روشن کن (ترجیحاً در حالت فقط پراکسی) و پورت SOCKS آن را بده. اگر در حالت VPN باشد، ستون «مستقیم» هم از تونل می‌گذرد.',
          style: TextStyle(
            color: AppTheme.muted(context),
            fontSize: 11,
            height: 1.7,
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            SizedBox(
              width: 110,
              child: TextField(
                controller: _port,
                textDirection: TextDirection.ltr,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'SOCKS port'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: FilledButton.tonal(
                onPressed: _running ? null : _run,
                child: Text(_running ? 'در حال بررسی' : 'مقایسه'),
              ),
            ),
          ],
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              _error!,
              style: const TextStyle(color: AppTheme.warning, fontSize: 12),
            ),
          ),
        for (final r in _rows)
          InfoRow(
            r.name,
            'مستقیم: ${r.direct}\nتونل: ${r.proxyMs == null ? 'ناموفق' : 'باز شد (${r.proxyMs} ms)'}',
          ),
      ],
    ),
  );
}
