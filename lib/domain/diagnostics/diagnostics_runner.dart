import '../../core/network/dns_probe.dart';
import '../../core/network/network_info.dart';
import '../../core/network/probes.dart';
import '../models/dns_test_result.dart';
import 'models.dart';

const diagnosticTargets = <({String name, String host, TargetGroup group})>[
  (name: 'آپارات', host: 'www.aparat.com', group: TargetGroup.domestic),
  (name: 'دیجی‌کالا', host: 'www.digikala.com', group: TargetGroup.domestic),
  (name: 'اسنپ', host: 'snapp.ir', group: TargetGroup.domestic),
  (name: 'Google', host: 'www.google.com', group: TargetGroup.international),
  (name: 'Cloudflare', host: 'www.cloudflare.com', group: TargetGroup.international),
  (name: 'GitHub', host: 'github.com', group: TargetGroup.international),
  (name: 'Wikipedia', host: 'www.wikipedia.org', group: TargetGroup.international),
  (name: 'YouTube', host: 'www.youtube.com', group: TargetGroup.restricted),
  (name: 'Instagram', host: 'www.instagram.com', group: TargetGroup.restricted),
  (name: 'Telegram', host: 'telegram.org', group: TargetGroup.restricted),
  (name: 'X', host: 'x.com', group: TargetGroup.restricted),
];

class DiagnosticsRunner {
  const DiagnosticsRunner();

  Future<Snapshot> run({void Function(String step, double progress)? onProgress}) async {
    void step(String label, double p) => onProgress?.call(label, p);

    step('خواندن وضعیت شبکه', 0.02);
    final network = await NetworkInfo.read();
    if (!network.connected) return Snapshot(network: network, sites: const [], takenAt: DateTime.now());

    step('بررسی دسترسی به سایت‌ها', 0.10);
    final sites = await Future.wait(diagnosticTargets.map((t) => checkSite(t.name, t.host, t.group)));

    step('بررسی مسیر مستقیم و DNS', 0.40);
    final raw = await Future.wait([tcpConnectMs('1.1.1.1', 443), tcpConnectMs('8.8.8.8', 443)]);
    final udp = await Future.wait([probeDns('1.1.1.1'), probeDns('8.8.8.8')]);
    // 192.0.2.1 is reserved for documentation: any reply is forged en route.
    final phantom = await probeDns('192.0.2.1');
    final ipv6 = await tcpConnectMs('2606:4700:4700::1111', 443);
    final identity = await readPublicIdentity();

    step('پینگ مودم و اینترنت', 0.60);
    final gateway = network.gateway;
    final gatewayPing = gateway == null || network.vpn || network.transport != 'Wi‑Fi' ? null : await ping(gateway);
    var internetPing = await ping('1.1.1.1', count: 15);
    if (internetPing == null || !internetPing.answered) internetPing = await ping('8.8.8.8', count: 15);

    step('اندازه‌گیری MTU', 0.82);
    final mtu = internetPing != null && internetPing.answered ? await discoverPathMtu('1.1.1.1') : null;

    step('جمع‌بندی', 1);
    return Snapshot(
      network: network,
      sites: sites,
      takenAt: DateTime.now(),
      rawIpReachable: raw.any((e) => e != null),
      udpDnsWorks: udp.any((e) => e.status == DnsTestStatus.success),
      // A timeout is the expected result; any DNS reply means interception.
      dnsIntercepted: phantom.status == DnsTestStatus.success || (phantom.error?.startsWith('DNS response') ?? false) || phantom.error == 'Empty DNS answer',
      ipv6Reachable: ipv6 != null,
      gatewayPing: gatewayPing,
      internetPing: internetPing,
      pathMtu: mtu,
      identity: identity.identity,
      clockSkew: identity.clockSkew,
    );
  }
}
