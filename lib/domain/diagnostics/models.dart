import '../../core/network/network_info.dart';

enum TargetGroup { domestic, international, restricted }

/// The first stage at which a connection to a site stopped working.
enum SiteStage { ok, dns, poisoned, tcp, tls, timeout, certificate }

class SiteCheck {
  final String name;
  final String host;
  final TargetGroup group;
  final SiteStage stage;
  final String? ip;
  final int? dnsMs;
  final int? tcpMs;
  final int? tlsMs;

  /// Set only when the system resolver failed or lied: the address found
  /// through DoH and whether the site opened through it.
  final String? dohIp;
  final bool? dohReachable;
  const SiteCheck({
    required this.name,
    required this.host,
    required this.group,
    required this.stage,
    this.ip,
    this.dnsMs,
    this.tcpMs,
    this.tlsMs,
    this.dohIp,
    this.dohReachable,
  });
  bool get ok => stage == SiteStage.ok;
}

class EncryptedDnsCheck {
  final String provider;
  final String kind; // DoH or DoT
  final bool ok;
  final int? ms;

  /// DoH URL template or DoT hostname the user can enter in settings.
  final String hint;
  final String? note;
  const EncryptedDnsCheck({
    required this.provider,
    required this.kind,
    required this.ok,
    required this.hint,
    this.ms,
    this.note,
  });
}

class PingStats {
  final int sent;
  final int received;
  final double? minMs;
  final double? avgMs;
  final double? maxMs;
  final double? jitterMs;
  const PingStats({
    required this.sent,
    required this.received,
    this.minMs,
    this.avgMs,
    this.maxMs,
    this.jitterMs,
  });
  double get lossPercent => sent == 0 ? 0 : (sent - received) * 100 / sent;

  /// No reply at all usually means ICMP is blocked, so it proves nothing.
  bool get answered => received > 0;
}

class PublicIdentity {
  final String ip;
  final String? country;
  final String? edge;
  final bool warp;
  const PublicIdentity({
    required this.ip,
    this.country,
    this.edge,
    this.warp = false,
  });
}

/// Raw measurements of one diagnostic run. A null value means "not measured".
class Snapshot {
  final NetworkInfo network;
  final List<SiteCheck> sites;
  final bool? rawIpReachable;
  final bool? udpDnsWorks;
  final bool? dnsIntercepted;
  final bool? ipv6Reachable;
  final PingStats? gatewayPing;
  final PingStats? internetPing;
  final int? pathMtu;
  final PublicIdentity? identity;
  final Duration? clockSkew;
  final DateTime takenAt;
  final List<EncryptedDnsCheck> encryptedDns;
  const Snapshot({
    required this.network,
    required this.sites,
    required this.takenAt,
    this.encryptedDns = const [],
    this.rawIpReachable,
    this.udpDnsWorks,
    this.dnsIntercepted,
    this.ipv6Reachable,
    this.gatewayPing,
    this.internetPing,
    this.pathMtu,
    this.identity,
    this.clockSkew,
  });

  Iterable<SiteCheck> group(TargetGroup g) => sites.where((s) => s.group == g);
}

enum Severity { critical, warning, info, good }

class Finding {
  final Severity severity;
  final String title;
  final String evidence;
  final List<String> actions;
  const Finding(
    this.severity,
    this.title,
    this.evidence, [
    this.actions = const [],
  ]);
}
