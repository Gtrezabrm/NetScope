import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/app_theme.dart';
import '../core/network/proxy_scan.dart';
import '../core/network/socks5.dart';
import 'widgets.dart';

/// Experimental: run the bundled Lantern proxy (no VPN) for use by PattNG.
class LanternPanel extends StatefulWidget {
  const LanternPanel({super.key});
  @override
  State<LanternPanel> createState() => _LanternPanelState();
}

class _LanternPanelState extends State<LanternPanel> {
  static const _channel = MethodChannel('netscope/lantern');
  static const _port = 18071;

  Timer? _timer;
  bool _available = false;
  bool _running = false;
  bool _testing = false;
  String _log = '';
  String? _testResult;
  LocalProxy? _proxy;

  @override
  void initState() {
    super.initState();
    _refresh();
    _timer = Timer.periodic(const Duration(seconds: 3), (_) => _refresh());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    try {
      final s = await _channel.invokeMapMethod<String, Object?>('status');
      final running = s?['running'] == true;
      var proxy = _proxy;
      if (!running) {
        proxy = null;
      } else if (proxy == null) {
        final kind = await identifyProxy(_port);
        if (kind != null) proxy = LocalProxy(_port, kind);
      }
      if (!mounted) return;
      if (_available == (s?['available'] == true) &&
          _running == running &&
          _log == '${s?['log'] ?? ''}' &&
          _proxy == proxy) {
        return;
      }
      setState(() {
        _available = s?['available'] == true;
        _running = running;
        _log = '${s?['log'] ?? ''}';
        _proxy = proxy;
      });
    } on PlatformException catch (_) {
    } on MissingPluginException catch (_) {}
  }

  Future<void> _toggle() async {
    try {
      await _channel.invokeMethod<void>(_running ? 'stop' : 'start');
    } on PlatformException catch (e) {
      if (mounted) setState(() => _testResult = e.message);
    }
    await _refresh();
  }

  Future<void> _test() async {
    setState(() {
      _testing = true;
      _testResult = null;
    });
    String result;
    try {
      final ms = await tlsViaSocks5('www.youtube.com', proxyPort: _port);
      result = 'YouTube از داخل Lantern باز شد ($ms ms)';
    } catch (e) {
      result = 'هنوز وصل نیست: $e';
    }
    if (mounted) {
      setState(() {
        _testing = false;
        _testResult = result;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final muted = TextStyle(
      color: AppTheme.muted(context),
      fontSize: 11,
      height: 1.7,
    );
    final command = _proxy?.aetherCommand;
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'پراکسی داخلی Lantern (آزمایشی)',
            style: TextStyle(fontWeight: FontWeight.w800),
          ),
          Text(
            _available
                ? 'VPN خاموش باشد و Lantern را روشن کن. بعد در PattNG برنامه NetScope را از VPN مستثنا کن.'
                : 'هسته Lantern فقط در APK نوع arm64-v8a هست.',
            style: muted,
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              FilledButton(
                onPressed: _available ? _toggle : null,
                child: Text(_running ? 'خاموش کن' : 'روشن کن'),
              ),
              OutlinedButton(
                onPressed: _running && !_testing ? _test : null,
                child: Text(_testing ? 'در حال آزمایش' : 'آزمایش اتصال'),
              ),
            ],
          ),
          if (_testResult != null) Text(_testResult!, style: muted),
          if (command != null) ...[
            const SizedBox(height: 8),
            Text('دستور برای PattNG:', style: muted),
            SelectableText(
              command,
              textDirection: TextDirection.ltr,
              style: const TextStyle(fontSize: 11),
            ),
            TextButton(
              onPressed: () => Clipboard.setData(ClipboardData(text: command)),
              child: const Text('کپی دستور'),
            ),
          ],
          if (_log.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              _log.split('\n').reversed.take(8).toList().reversed.join('\n'),
              textDirection: TextDirection.ltr,
              style: muted.copyWith(fontSize: 9),
            ),
            TextButton(
              onPressed: () => Clipboard.setData(ClipboardData(text: _log)),
              child: const Text('کپی گزارش Lantern'),
            ),
          ],
        ],
      ),
    );
  }
}
