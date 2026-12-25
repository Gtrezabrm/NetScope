import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/app_theme.dart';
import '../core/network/proxy_scan.dart';
import 'widgets.dart';

/// Experimental: find a tunnel app's local proxy (for example Lantern) and
/// build the matching Aether command for PattNG.
class ProxyScanPanel extends StatefulWidget {
  const ProxyScanPanel({super.key});
  @override
  State<ProxyScanPanel> createState() => _ProxyScanPanelState();
}

class _ProxyScanPanelState extends State<ProxyScanPanel> {
  List<LocalProxy>? _found;
  double? _progress;

  Future<void> _scan() async {
    setState(() {
      _found = null;
      _progress = 0;
    });
    final found = await scanLocalProxies(
      onProgress: (p) {
        if (mounted) setState(() => _progress = p);
      },
    );
    if (!mounted) return;
    setState(() {
      _found = found;
      _progress = null;
    });
  }

  static String _label(ProxyKind kind) => switch (kind) {
    ProxyKind.socksUdp => 'SOCKS5 با UDP: فقط هندشیک از آن رد می‌شود',
    ProxyKind.socksTcp => 'SOCKS5 بدون UDP: کل ترافیک از آن رد می‌شود',
    ProxyKind.http => 'HTTP: کل ترافیک از آن رد می‌شود',
  };

  @override
  Widget build(BuildContext context) {
    final muted = TextStyle(
      color: AppTheme.muted(context),
      fontSize: 11,
      height: 1.7,
    );
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'زنجیر با Lantern (آزمایشی)',
            style: TextStyle(fontWeight: FontWeight.w800),
          ),
          Text(
            'Lantern را وصل کن و جست‌وجو را بزن. دستور را در پروفایل Aether برنامه PattNG بگذار و Lantern را در PattNG از VPN مستثنا کن.',
            style: muted,
          ),
          const SizedBox(height: 8),
          if (_progress != null) LinearProgressIndicator(value: _progress),
          FilledButton.tonal(
            onPressed: _progress == null ? _scan : null,
            child: const Text('جست‌وجوی پراکسی روی گوشی'),
          ),
          if (_found != null && _found!.isEmpty)
            Text(
              'پراکسی محلی پیدا نشد. اگر Lantern حالت Proxy دارد، آن را روشن کن.',
              style: muted,
            ),
          for (final proxy in _found ?? const <LocalProxy>[]) ...[
            const SizedBox(height: 8),
            Text('پورت ${proxy.port} • ${_label(proxy.kind)}', style: muted),
            Row(
              children: [
                Expanded(
                  child: SelectableText(
                    proxy.aetherCommand,
                    textDirection: TextDirection.ltr,
                    style: const TextStyle(fontSize: 11),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.copy_rounded, size: 18),
                  tooltip: 'کپی دستور',
                  onPressed: () => Clipboard.setData(
                    ClipboardData(text: proxy.aetherCommand),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
