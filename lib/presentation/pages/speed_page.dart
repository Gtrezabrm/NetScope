import 'package:flutter/material.dart';
import '../../core/app_theme.dart';
import '../../core/network/network_info.dart';
import '../../domain/diagnostics/speed_test.dart';
import '../widgets.dart';

class SpeedPage extends StatefulWidget {
  final NetworkInfo network;

  /// False while another tab is shown: a running test is stopped then.
  final bool active;
  const SpeedPage({super.key, required this.network, this.active = true});
  @override
  State<SpeedPage> createState() => _SpeedPageState();
}

class _SpeedPageState extends State<SpeedPage> {
  final _test = SpeedTest();
  SpeedResult? _result;
  bool _running = false;
  bool _cancelled = false;
  String _phase = '';
  double? _live;

  @override
  void didUpdateWidget(SpeedPage old) {
    super.didUpdateWidget(old);
    if (old.active && !widget.active && _running) {
      _cancelled = true;
      _test.cancel();
    }
  }

  @override
  void dispose() {
    _test.cancel();
    super.dispose();
  }

  Future<void> _run() async {
    if (_running) return;
    setState(() {
      _running = true;
      _cancelled = false;
      _result = null;
      _live = null;
      _phase = '';
    });
    try {
      final r = await _test.run(
        onUpdate: (phase, live) {
          if (mounted) {
            setState(() {
              _phase = phase;
              _live = live;
            });
          }
        },
      );
      if (mounted && !_cancelled) setState(() => _result = r);
    } catch (e) {
      if (mounted && !_cancelled) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('تست سرعت ناموفق بود: $e')));
      }
    } finally {
      if (mounted) setState(() => _running = false);
    }
  }

  String _fmt(double? v, String unit) =>
      v == null ? '—' : '${v.toStringAsFixed(v < 10 ? 2 : 0)} $unit';

  List<String> _advice(SpeedResult r) {
    if (r.idleMs == null) {
      return const [
        'سرور تست سرعت (speed.cloudflare.com) در دسترس نیست. از بخش عیب‌یابی مسیر بین‌الملل را بررسی کن.',
      ];
    }
    final out = <String>[];
    final down = r.downloadMbps;
    if (down == null) {
      out.add(
        'دانلود اندازه‌گیری نشد؛ اتصال در میانه تست قطع شده یا مسدود است.',
      );
    } else if (down < 2) {
      out.add(
        'سرعت دانلود بسیار پایین است. نزدیک پنجره یا مودم و در ساعت دیگری دوباره تست بگیر.',
      );
    } else if (down < 10) {
      out.add(
        'سرعت برای وب‌گردی کافی است ولی ویدیوی باکیفیت ممکن است مکث کند.',
      );
    } else {
      out.add('سرعت دانلود برای کارهای معمول و ویدیوی HD مناسب است.');
    }
    if (r.throttled) {
      out.add(
        'سرعت در میانه دانلود به‌شدت افت کرد. این الگو با کاهش عمدی سرعت پس از چند ثانیه (throttling) سازگار است؛ تست‌های کوتاه آن را نمی‌بینند.',
      );
    }
    if (r.uploadMbps != null && r.uploadMbps! < 1) {
      out.add('آپلود پایین است؛ تماس تصویری و ارسال فایل کند خواهد بود.');
    }
    final bloat = r.bloatMs;
    if (bloat != null && bloat > 100) {
      out.add(
        'هنگام مصرف، تأخیر ${bloat.toStringAsFixed(0)} ms بیشتر می‌شود (Bufferbloat). اگر مودم QoS یا SQM دارد فعالش کن.',
      );
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final r = _result;
    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 22, 20, 30),
        children: [
          const PageTitle(
            'تست سرعت',
            'دانلود، آپلود و تأخیر زیر بار تا سرور Cloudflare.',
          ),
          Panel(
            child: Column(
              children: [
                Text(
                  _running ? _phase : 'آماده',
                  style: TextStyle(color: AppTheme.muted(context)),
                ),
                const SizedBox(height: 8),
                Text(
                  _running
                      ? _fmt(_live, 'Mbps')
                      : _fmt(r?.downloadMbps, 'Mbps'),
                  textDirection: TextDirection.ltr,
                  style: const TextStyle(
                    fontSize: 38,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 14),
                if (_running) ...[
                  const LinearProgressIndicator(),
                  TextButton.icon(
                    onPressed: () {
                      _cancelled = true;
                      _test.cancel();
                    },
                    icon: const Icon(Icons.stop_rounded),
                    label: const Text('توقف'),
                  ),
                ] else
                  SizedBox(
                    width: double.infinity,
                    height: 52,
                    child: FilledButton.icon(
                      onPressed: widget.network.connected ? _run : null,
                      icon: const Icon(Icons.speed_rounded),
                      label: const Text('شروع تست'),
                    ),
                  ),
                const SizedBox(height: 8),
                Text(
                  widget.network.metered
                      ? 'این شبکه حجمی است. تست روی خط سریع ممکن است ده‌ها مگابایت مصرف کند.'
                      : 'تست از حجم اینترنت مصرف می‌کند.',
                  style: TextStyle(
                    color: widget.network.metered
                        ? AppTheme.warning
                        : AppTheme.muted(context),
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
          if (r != null) ...[
            Panel(
              child: Column(
                children: [
                  InfoRow('دانلود', _fmt(r.downloadMbps, 'Mbps')),
                  InfoRow('آپلود', _fmt(r.uploadMbps, 'Mbps')),
                  InfoRow('تأخیر آزاد', _fmt(r.idleMs, 'ms')),
                  InfoRow('تأخیر زیر دانلود', _fmt(r.loadedMs, 'ms')),
                  InfoRow('حجم مصرف‌شده', _fmt(r.bytesUsed / 1000000, 'MB')),
                ],
              ),
            ),
            Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final a in _advice(r))
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Text(
                        '• $a',
                        style: const TextStyle(fontSize: 12, height: 1.7),
                      ),
                    ),
                  const SizedBox(height: 6),
                  Text(
                    'تأخیر اینجا زمان یک درخواست HTTPS است و با پینگ ICMP یکی نیست. نتیجه فقط مسیر تا Cloudflare را نشان می‌دهد؛ طبق گزارش‌ها Cloudflare روی بعضی اپراتورهای ایران جداگانه کند می‌شود، پس سرعت سایر مسیرها ممکن است فرق کند.',
                    style: TextStyle(
                      color: AppTheme.muted(context),
                      fontSize: 10,
                      height: 1.7,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
