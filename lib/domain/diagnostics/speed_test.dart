import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

class SpeedResult {
  final double? downloadMbps;
  final double? uploadMbps;
  final double? idleMs;
  final double? loadedMs;
  final int bytesUsed;

  /// Download rate per half second, used to spot a slowdown mid-transfer.
  final List<double> downSeries;
  const SpeedResult({
    this.downloadMbps,
    this.uploadMbps,
    this.idleMs,
    this.loadedMs,
    required this.bytesUsed,
    this.downSeries = const [],
  });

  bool get throttled => detectThrottle(downSeries);

  /// Extra delay while the link is busy (bufferbloat).
  double? get bloatMs =>
      idleMs == null || loadedMs == null ? null : max(0.0, loadedMs! - idleMs!);
}

double? median(List<double> values) {
  if (values.isEmpty) return null;
  final s = [...values]..sort();
  final m = s.length ~/ 2;
  return s.length.isOdd ? s[m] : (s[m - 1] + s[m]) / 2;
}

/// True when a transfer starts fast and then collapses. Reported for Iran as
/// "stealth throttling" after the first few packets of a flow; short tests
/// miss it. Needs at least 4 seconds of samples.
bool detectThrottle(List<double> series) {
  if (series.length < 8) return false;
  final early = series.take(3).reduce((a, b) => a + b) / 3;
  final late = series.skip(series.length - 4).reduce((a, b) => a + b) / 4;
  // A rate of almost exactly zero means the link died (roaming, handover),
  // which is an outage rather than throttling.
  return early >= 1.0 && late > 0.005 && late < early * 0.35;
}

double mbps(int bytes, Duration time) =>
    time.inMicroseconds <= 0 ? 0 : bytes * 8 / time.inMicroseconds;

/// Measures throughput against Cloudflare's public speed endpoints.
class SpeedTest {
  static const _host = 'speed.cloudflare.com';
  static const _phase = Duration(seconds: 8);
  static const _warmup = Duration(milliseconds: 1500);

  bool _cancelled = false;
  int _used = 0;
  final _clients = <HttpClient>{};

  void cancel() {
    _cancelled = true;
    for (final c in _clients.toList()) {
      c.close(force: true);
    }
  }

  HttpClient _client() {
    final c = HttpClient()
      ..connectionTimeout = const Duration(seconds: 5)
      ..autoUncompress = false;
    _clients.add(c);
    return c;
  }

  Future<double?> _latency(HttpClient client) async {
    final watch = Stopwatch()..start();
    try {
      final request = await client
          .getUrl(Uri.https(_host, '/__down', {'bytes': '0'}))
          .timeout(const Duration(seconds: 4));
      final response = await request.close().timeout(
        const Duration(seconds: 4),
      );
      await response.drain<void>().timeout(const Duration(seconds: 4));
      return response.statusCode == 200
          ? watch.elapsedMicroseconds / 1000
          : null;
    } catch (_) {
      return null;
    }
  }

  Future<List<double>> _samplePings(bool Function() active) async {
    final client = _client();
    final out = <double>[];
    await _latency(client); // opens the connection; not counted
    while (active() && !_cancelled) {
      final ms = await _latency(client);
      if (ms != null) out.add(ms);
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
    client.close(force: true);
    return out;
  }

  Future<({double? mbps, List<double> series})> _transfer(
    bool upload,
    void Function(double mbps) onLive,
  ) async {
    final client = _client();
    final watch = Stopwatch()..start();
    var counted = 0;
    var running = true;
    var lastCounted = Duration.zero;
    final series = <double>[];
    var prevCounted = 0;
    final chunk = Uint8List(64 * 1024);

    void count(int bytes) {
      _used += bytes;
      if (watch.elapsed > _warmup) {
        counted += bytes;
        lastCounted = watch.elapsed;
      }
    }

    Future<void> worker() async {
      while (running && !_cancelled) {
        try {
          if (upload) {
            const chunks = 4; // 256 KiB per request
            final request = await client.postUrl(Uri.https(_host, '/__up'));
            request.contentLength = chunk.length * chunks;
            for (var i = 0; i < chunks; i++) {
              request.add(chunk);
              await request.flush();
            }
            final response = await request.close();
            await response.drain<void>();
            if (response.statusCode != 200) return;
            // Only bytes the server acknowledged are counted.
            if (running) count(chunk.length * chunks);
          } else {
            final request = await client.getUrl(
              Uri.https(_host, '/__down', {'bytes': '10000000'}),
            );
            final response = await request.close();
            if (response.statusCode != 200) return;
            await for (final data in response) {
              if (!running || _cancelled) break;
              count(data.length);
            }
          }
        } catch (_) {
          if (running && !_cancelled) {
            await Future<void>.delayed(const Duration(milliseconds: 300));
          }
        }
      }
    }

    final ticker = Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (watch.elapsed > _warmup) {
        onLive(mbps(counted, watch.elapsed - _warmup));
        series.add((counted - prevCounted) * 8 / 0.5 / 1000000);
        prevCounted = counted;
      }
    });
    final workers = Future.wait(List.generate(4, (_) => worker()));
    await Future.any<void>([workers, Future<void>.delayed(_phase)]);
    running = false;
    // Uploads are counted per acknowledged request, so the window ends at the
    // last acknowledgement; in-flight data must not dilute the rate.
    final measured = (upload ? lastCounted : watch.elapsed) - _warmup;
    final total = counted;
    ticker.cancel();
    client.close(force: true);
    await workers;
    return (mbps: total == 0 ? null : mbps(total, measured), series: series);
  }

  Future<SpeedResult> run({
    required void Function(String phase, double? live) onUpdate,
  }) async {
    _cancelled = false;
    _used = 0;
    try {
      onUpdate('اندازه‌گیری تأخیر', null);
      var n = 0;
      final idle = await _samplePings(() => n++ < 8);
      if (idle.isEmpty) return const SpeedResult(bytesUsed: 0);

      onUpdate('دانلود', null);
      var downloading = true;
      final loadedFuture = _samplePings(() => downloading);
      final downResult = await _transfer(false, (v) => onUpdate('دانلود', v));
      final down = downResult.mbps;
      downloading = false;
      final loaded = await loadedFuture;

      double? up;
      if (!_cancelled) {
        onUpdate('آپلود', null);
        up = (await _transfer(true, (v) => onUpdate('آپلود', v))).mbps;
      }
      return SpeedResult(
        downloadMbps: down,
        uploadMbps: up,
        idleMs: median(idle),
        loadedMs: median(loaded),
        bytesUsed: _used,
        downSeries: downResult.series,
      );
    } finally {
      for (final c in _clients) {
        c.close(force: true);
      }
      _clients.clear();
    }
  }
}
