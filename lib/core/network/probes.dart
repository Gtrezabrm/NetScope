import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import '../../domain/diagnostics/models.dart';

const _timeout = Duration(seconds: 5);

/// Private, loopback or null addresses returned for a public site indicate a
/// tampered DNS answer.
bool isBogusPublicAddress(String ip) {
  if (ip == '0.0.0.0' || ip == '::' || ip == '::1') return true;
  final p = ip.split('.').map(int.tryParse).toList();
  if (p.length != 4 || p.contains(null)) return false;
  final a = p[0]!, b = p[1]!;
  return a == 10 || a == 127 || (a == 172 && b >= 16 && b <= 31) || (a == 192 && b == 168);
}

Future<List<InternetAddress>> _lookup(String host) async {
  try {
    return await InternetAddress.lookup(host).timeout(_timeout);
  } catch (_) {
    return const [];
  }
}

/// Walks DNS → TCP → TLS so the report shows exactly where access breaks.
Future<SiteCheck> checkSite(String name, String host, TargetGroup group) async {
  SiteCheck result(SiteStage stage, {String? ip, int? dns, int? tcp, int? tls}) =>
      SiteCheck(name: name, host: host, group: group, stage: stage, ip: ip, dnsMs: dns, tcpMs: tcp, tlsMs: tls);

  final watch = Stopwatch()..start();
  var found = await _lookup(host);
  // One retry: parallel lookups on a slow resolver can time out once.
  if (found.isEmpty) {
    watch.reset();
    found = await _lookup(host);
  }
  if (found.isEmpty) return result(SiteStage.dns);
  final address = found.firstWhere((a) => a.type == InternetAddressType.IPv4, orElse: () => found.first);
  final dnsMs = watch.elapsedMilliseconds;
  final ip = address.address;
  if (isBogusPublicAddress(ip)) return result(SiteStage.poisoned, ip: ip, dns: dnsMs);

  watch.reset();
  Socket socket;
  try {
    socket = await Socket.connect(address, 443, timeout: _timeout);
  } catch (_) {
    return result(SiteStage.tcp, ip: ip, dns: dnsMs);
  }
  final tcpMs = watch.elapsedMilliseconds;

  watch.reset();
  try {
    final secure = await SecureSocket.secure(socket, host: host).timeout(_timeout);
    final tlsMs = watch.elapsedMilliseconds;
    secure.destroy();
    return result(SiteStage.ok, ip: ip, dns: dnsMs, tcp: tcpMs, tls: tlsMs);
  } on TimeoutException {
    socket.destroy();
    return result(SiteStage.timeout, ip: ip, dns: dnsMs, tcp: tcpMs);
  } catch (e) {
    socket.destroy();
    final stage = e.toString().contains('CERTIFICATE') ? SiteStage.certificate : SiteStage.tls;
    return result(stage, ip: ip, dns: dnsMs, tcp: tcpMs);
  }
}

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
  final counts = RegExp(r'(\d+) packets transmitted, (\d+)(?: packets)? received').firstMatch(output);
  if (counts == null) return null;
  final rtt = RegExp(r'= ([\d.]+)/([\d.]+)/([\d.]+)/([\d.]+) ms').firstMatch(output);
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
    final r = await Process.run('/system/bin/ping', ['-n', '-c', '$count', '-i', '0.3', '-W', '2', host])
        .timeout(Duration(seconds: count * 2 + 5));
    return parsePing('${r.stdout}');
  } catch (_) {
    return null;
  }
}

/// Largest packet that crosses the path with "do not fragment" set.
Future<int?> discoverPathMtu(String host) async {
  Future<bool> attempt(int payload) async {
    try {
      final r = await Process.run('/system/bin/ping', ['-n', '-c', '2', '-i', '0.3', '-W', '2', '-M', 'do', '-s', '$payload', host])
          .timeout(const Duration(seconds: 8));
      return (parsePing('${r.stdout}')?.received ?? 0) > 0;
    } catch (_) {
      return false;
    }
  }

  // Retried so random packet loss is not mistaken for a size limit.
  Future<bool> fits(int payload) async => await attempt(payload) || await attempt(payload);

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
Future<({PublicIdentity? identity, Duration? clockSkew})> readPublicIdentity() async {
  final client = HttpClient()..connectionTimeout = _timeout;
  try {
    final nonce = Random().nextInt(1 << 30);
    final request = await client.getUrl(Uri.parse('https://www.cloudflare.com/cdn-cgi/trace?n=$nonce')).timeout(_timeout);
    final response = await request.close().timeout(_timeout);
    final serverDate = response.headers.date;
    final skew = serverDate == null ? null : DateTime.now().toUtc().difference(serverDate.toUtc());
    final body = await response.transform(utf8.decoder).join().timeout(_timeout);
    final map = <String, String>{
      for (final line in const LineSplitter().convert(body))
        if (line.contains('=')) line.substring(0, line.indexOf('=')): line.substring(line.indexOf('=') + 1),
    };
    final ip = map['ip'];
    return (
      identity: ip == null ? null : PublicIdentity(ip: ip, country: map['loc'], edge: map['colo'], warp: map['warp'] == 'on'),
      clockSkew: skew,
    );
  } catch (_) {
    return (identity: null, clockSkew: null);
  } finally {
    client.close(force: true);
  }
}
