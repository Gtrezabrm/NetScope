import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import '../../domain/diagnostics/models.dart';

const _timeout = Duration(seconds: 5);

/// Static addresses that Iranian DNS injectors are documented to return
/// (IRBlock, USENIX Security 2025; Lange, FOCI 2025). The last one is the
/// Google SafeSearch address injected for Google-related names.
const knownInjectedIps = {
  '10.10.34.34',
  '10.10.34.35',
  '10.10.34.36',
  '216.239.38.120',
};

/// Private, loopback or null addresses returned for a public site indicate a
/// tampered DNS answer.
bool isBogusPublicAddress(String ip) {
  if (ip == '0.0.0.0' || ip == '::' || ip == '::1') return true;
  final p = ip.split('.').map(int.tryParse).toList();
  if (p.length != 4 || p.contains(null)) return false;
  final a = p[0]!, b = p[1]!;
  return a == 10 ||
      a == 127 ||
      (a == 172 && b >= 16 && b <= 31) ||
      (a == 192 && b == 168);
}

bool looksInjected(String host, String ip) {
  if (host.contains('forcesafesearch')) return false;
  return knownInjectedIps.contains(ip) || isBogusPublicAddress(ip);
}

/// A records from a DNS-over-HTTPS JSON response.
List<String> parseDohAnswer(String body) {
  try {
    final json = jsonDecode(body);
    if (json is! Map) return const [];
    final answers = json['Answer'];
    if (answers is! List) return const [];
    return [
      for (final a in answers)
        if (a is Map && a['type'] == 1 && a['data'] is String)
          a['data'] as String,
    ];
  } catch (_) {
    return const [];
  }
}

/// Resolves through DoH. The resolvers are addressed by IP, so no SNI is sent.
Future<List<String>> dohLookup(String host) async {
  final urls = [
    Uri.https('1.1.1.1', '/dns-query', {'name': host, 'type': 'A'}),
    Uri.https('8.8.8.8', '/resolve', {'name': host, 'type': 'A'}),
  ];
  for (final url in urls) {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 4);
    try {
      final request = await client
          .getUrl(url)
          .timeout(const Duration(seconds: 4));
      request.headers.set('accept', 'application/dns-json');
      final response = await request.close().timeout(
        const Duration(seconds: 4),
      );
      final body = await response
          .transform(utf8.decoder)
          .join()
          .timeout(const Duration(seconds: 4));
      final ips = parseDohAnswer(
        body,
      ).where((ip) => !looksInjected(host, ip)).toList();
      if (ips.isNotEmpty) return ips;
    } catch (_) {
      // try the next provider
    } finally {
      client.close(force: true);
    }
  }
  return const [];
}

Future<List<InternetAddress>> _lookup(String host) async {
  try {
    return await InternetAddress.lookup(host).timeout(_timeout);
  } catch (_) {
    return const [];
  }
}

Future<({SiteStage stage, int? tcp, int? tls})> _tcpTls(
  InternetAddress address,
  String host,
) async {
  final watch = Stopwatch()..start();
  Socket socket;
  try {
    socket = await Socket.connect(address, 443, timeout: _timeout);
  } catch (_) {
    return (stage: SiteStage.tcp, tcp: null, tls: null);
  }
  final tcpMs = watch.elapsedMilliseconds;
  watch.reset();
  try {
    final secure = await SecureSocket.secure(
      socket,
      host: host,
    ).timeout(_timeout);
    final tlsMs = watch.elapsedMilliseconds;
    secure.destroy();
    return (stage: SiteStage.ok, tcp: tcpMs, tls: tlsMs);
  } on TimeoutException {
    socket.destroy();
    return (stage: SiteStage.timeout, tcp: tcpMs, tls: null);
  } catch (e) {
    socket.destroy();
    return (
      stage: e.toString().contains('CERTIFICATE')
          ? SiteStage.certificate
          : SiteStage.tls,
      tcp: tcpMs,
      tls: null,
    );
  }
}

/// A silent TLS timeout is retried once so a single slow handshake is not
/// reported as a block.
Future<({SiteStage stage, int? tcp, int? tls})> _tcpTlsRetry(
  InternetAddress address,
  String host,
) async {
  var r = await _tcpTls(address, host);
  if (r.stage == SiteStage.timeout) r = await _tcpTls(address, host);
  return r;
}

/// Walks DNS → TCP → TLS so the report shows exactly where access breaks.
/// When the system resolver fails or returns a forged address, the site is
/// retried through DoH to tell a DNS-only block from a deeper one.
Future<SiteCheck> checkSite(String name, String host, TargetGroup group) async {
  final watch = Stopwatch()..start();
  var found = await _lookup(host);
  // One retry: parallel lookups on a slow resolver can time out once.
  if (found.isEmpty) {
    watch.reset();
    found = await _lookup(host);
  }
  final dnsMs = watch.elapsedMilliseconds;
  final address = found.isEmpty
      ? null
      : found.firstWhere(
          (a) => a.type == InternetAddressType.IPv4,
          orElse: () => found.first,
        );

  SiteCheck build(
    SiteStage stage, {
    String? ip,
    int? tcp,
    int? tls,
    String? dohIp,
    bool? dohOk,
  }) => SiteCheck(
    name: name,
    host: host,
    group: group,
    stage: stage,
    ip: ip,
    dnsMs: dnsMs,
    tcpMs: tcp,
    tlsMs: tls,
    dohIp: dohIp,
    dohReachable: dohOk,
  );

  if (address == null || looksInjected(host, address.address)) {
    final stage = address == null ? SiteStage.dns : SiteStage.poisoned;
    final doh = await dohLookup(host);
    final dohAddress = doh.isEmpty ? null : InternetAddress.tryParse(doh.first);
    if (dohAddress == null) return build(stage, ip: address?.address);
    final r = await _tcpTlsRetry(dohAddress, host);
    return build(
      stage,
      ip: address?.address,
      dohIp: dohAddress.address,
      dohOk: r.stage == SiteStage.ok,
    );
  }
  final r = await _tcpTlsRetry(address, host);
  if (r.stage != SiteStage.ok) {
    // A forged address that is not on any list still fails here. If DoH gives
    // a different address that works, the system answer was the problem.
    final doh = await dohLookup(host);
    final alt = doh
        .where((ip) => ip != address.address)
        .map(InternetAddress.tryParse)
        .whereType<InternetAddress>()
        .firstOrNull;
    if (alt != null) {
      final r2 = await _tcpTlsRetry(alt, host);
      if (r2.stage == SiteStage.ok) {
        return build(
          SiteStage.poisoned,
          ip: address.address,
          dohIp: alt.address,
          dohOk: true,
        );
      }
      return build(
        r.stage,
        ip: address.address,
        tcp: r.tcp,
        tls: r.tls,
        dohIp: alt.address,
        dohOk: false,
      );
    }
  }
  return build(r.stage, ip: address.address, tcp: r.tcp, tls: r.tls);
}

Future<EncryptedDnsCheck> checkDoh(
  String provider,
  Uri url,
  String template,
) async {
  final watch = Stopwatch()..start();
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 4);
  EncryptedDnsCheck result(bool ok, [String? note]) => EncryptedDnsCheck(
    provider: provider,
    kind: 'DoH',
    ok: ok,
    ms: ok ? watch.elapsedMilliseconds : null,
    hint: template,
    note: note,
  );
  try {
    final request = await client.getUrl(url).timeout(_timeout);
    request.headers.set('accept', 'application/dns-json');
    final response = await request.close().timeout(_timeout);
    final body = await response
        .transform(utf8.decoder)
        .join()
        .timeout(_timeout);
    final ok = response.statusCode == 200 && parseDohAnswer(body).isNotEmpty;
    return result(ok, ok ? null : 'پاسخ معتبر نبود');
  } on HandshakeException {
    return result(false, 'TLS برقرار نشد');
  } catch (_) {
    return result(false, 'اتصال برقرار نشد');
  } finally {
    client.close(force: true);
  }
}

/// TLS to port 853 with the hostname as SNI, exactly what Android's
/// "Private DNS" does.
Future<EncryptedDnsCheck> checkDot(
  String provider,
  String ip,
  String hostname,
) async {
  final watch = Stopwatch()..start();
  Socket? socket;
  EncryptedDnsCheck result(bool ok, [String? note]) => EncryptedDnsCheck(
    provider: provider,
    kind: 'DoT',
    ok: ok,
    ms: ok ? watch.elapsedMilliseconds : null,
    hint: hostname,
    note: note,
  );
  try {
    socket = await Socket.connect(ip, 853, timeout: _timeout);
    final secure = await SecureSocket.secure(
      socket,
      host: hostname,
    ).timeout(_timeout);
    secure.destroy();
    return result(true);
  } on TimeoutException {
    socket?.destroy();
    return result(false, 'بی‌پاسخ');
  } catch (_) {
    socket?.destroy();
    return result(false, 'مسدود یا ناموفق');
  }
}

Future<List<EncryptedDnsCheck>> checkEncryptedDns() => Future.wait([
  checkDoh(
    'Cloudflare',
    Uri.https('1.1.1.1', '/dns-query', {'name': 'example.com', 'type': 'A'}),
    'https://1.1.1.1/dns-query',
  ),
  checkDoh(
    'Google',
    Uri.https('8.8.8.8', '/resolve', {'name': 'example.com', 'type': 'A'}),
    'https://8.8.8.8/dns-query',
  ),
  checkDot('Cloudflare', '1.1.1.1', 'one.one.one.one'),
  checkDot('Google', '8.8.8.8', 'dns.google'),
  checkDot('Quad9', '9.9.9.9', 'dns.quad9.net'),
]);

Future<int?> tcpConnectMs(String host, int port) async {
  final watch = Stopwatch()..start();
  try {
    final socket = await Socket.connect(host, port, timeout: _timeout);
    final ms = watch.elapsedMilliseconds;
    socket.destroy();
    return ms;
  } catch (_) {
    return null;
  }
}

PingStats? parsePing(String output) {
  final counts = RegExp(
    r'(\d+) packets transmitted, (\d+)(?: packets)? received',
  ).firstMatch(output);
  if (counts == null) return null;
  final rtt = RegExp(
    r'= ([\d.]+)/([\d.]+)/([\d.]+)/([\d.]+) ms',
  ).firstMatch(output);
  return PingStats(
    sent: int.parse(counts.group(1)!),
    received: int.parse(counts.group(2)!),
    minMs: rtt == null ? null : double.parse(rtt.group(1)!),
    avgMs: rtt == null ? null : double.parse(rtt.group(2)!),
    maxMs: rtt == null ? null : double.parse(rtt.group(3)!),
    jitterMs: rtt == null ? null : double.parse(rtt.group(4)!),
  );
}

/// Real ICMP ping through the Android system binary.
Future<PingStats?> ping(String host, {int count = 10}) async {
  try {
    final r = await Process.run('/system/bin/ping', [
      '-n',
      '-c',
      '$count',
      '-i',
      '0.3',
      '-W',
      '2',
      host,
    ]).timeout(Duration(seconds: count * 2 + 5));
    return parsePing('${r.stdout}');
  } catch (_) {
    return null;
  }
}

/// Largest packet that crosses the path with "do not fragment" set.
Future<int?> discoverPathMtu(String host) async {
  Future<bool> attempt(int payload) async {
    try {
      final r = await Process.run('/system/bin/ping', [
        '-n',
        '-c',
        '2',
        '-i',
        '0.3',
        '-W',
        '2',
        '-M',
        'do',
        '-s',
        '$payload',
        host,
      ]).timeout(const Duration(seconds: 8));
      return (parsePing('${r.stdout}')?.received ?? 0) > 0;
    } catch (_) {
      return false;
    }
  }

  // Retried so random packet loss is not mistaken for a size limit.
  Future<bool> fits(int payload) async =>
      await attempt(payload) || await attempt(payload);

  var low = 1172; // 1200-byte packet
  if (!await fits(low)) return null;
  var high = 1472; // 1500-byte packet
  while (low < high) {
    final mid = (low + high + 1) ~/ 2;
    if (await fits(mid)) {
      low = mid;
    } else {
      high = mid - 1;
    }
  }
  return low + 28;
}

/// Public IP as seen by Cloudflare, plus the device clock error.
Future<({PublicIdentity? identity, Duration? clockSkew})>
readPublicIdentity() async {
  final client = HttpClient()..connectionTimeout = _timeout;
  try {
    final nonce = Random().nextInt(1 << 30);
    final request = await client
        .getUrl(Uri.parse('https://www.cloudflare.com/cdn-cgi/trace?n=$nonce'))
        .timeout(_timeout);
    final response = await request.close().timeout(_timeout);
    final serverDate = response.headers.date;
    final skew = serverDate == null
        ? null
        : DateTime.now().toUtc().difference(serverDate.toUtc());
    final body = await response
        .transform(utf8.decoder)
        .join()
        .timeout(_timeout);
    final map = <String, String>{
      for (final line in const LineSplitter().convert(body))
        if (line.contains('='))
          line.substring(0, line.indexOf('=')): line.substring(
            line.indexOf('=') + 1,
          ),
    };
    final ip = map['ip'];
    return (
      identity: ip == null
          ? null
          : PublicIdentity(
              ip: ip,
              country: map['loc'],
              edge: map['colo'],
              warp: map['warp'] == 'on',
            ),
      clockSkew: skew,
    );
  } catch (_) {
    return (identity: null, clockSkew: null);
  } finally {
    client.close(force: true);
  }
}
