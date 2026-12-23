import 'package:flutter_test/flutter_test.dart';
import 'package:netscope/core/network/network_info.dart';
import 'package:netscope/core/network/probes.dart';
import 'package:netscope/domain/diagnostics/diagnoser.dart';
import 'package:netscope/domain/diagnostics/models.dart';
import 'package:netscope/domain/diagnostics/speed_test.dart';

const online = NetworkInfo(
  connected: true,
  validated: true,
  transport: 'Wi‑Fi',
  dnsServers: [],
);

SiteCheck site(TargetGroup group, SiteStage stage) =>
    SiteCheck(name: 'x', host: 'x.test', group: group, stage: stage);

Snapshot snap(
  List<SiteCheck> sites, {
  bool? rawIp,
  NetworkInfo network = online,
}) => Snapshot(
  network: network,
  sites: sites,
  takenAt: DateTime(2026),
  rawIpReachable: rawIp,
);

void main() {
  moreTests();
  test('no network is the only finding', () {
    const off = NetworkInfo(
      connected: false,
      validated: false,
      transport: '',
      dnsServers: [],
    );
    final f = diagnose(snap(const [], network: off));
    expect(f, hasLength(1));
    expect(f.single.severity, Severity.critical);
  });

  test('healthy connection reports good', () {
    final f = diagnose(
      snap([
        site(TargetGroup.domestic, SiteStage.ok),
        site(TargetGroup.international, SiteStage.ok),
      ], rawIp: true),
    );
    expect(f.single.severity, Severity.good);
  });

  test('domestic only access is detected', () {
    final f = diagnose(
      snap([
        site(TargetGroup.domestic, SiteStage.ok),
        site(TargetGroup.international, SiteStage.tcp),
      ], rawIp: false),
    );
    expect(f.any((e) => e.title.contains('داخلی')), isTrue);
  });

  test('DNS failure with working raw IP blames DNS', () {
    final f = diagnose(
      snap([
        site(TargetGroup.domestic, SiteStage.dns),
        site(TargetGroup.international, SiteStage.dns),
      ], rawIp: true),
    );
    expect(f.any((e) => e.title == 'مشکل از DNS است'), isTrue);
  });

  test('parses Android ping output', () {
    final p = parsePing(
      '10 packets transmitted, 9 received, 10% packet loss, time 2713ms\nrtt min/avg/max/mdev = 20.1/25.5/40.0/5.2 ms\n',
    )!;
    expect(p.lossPercent, 10);
    expect(p.avgMs, 25.5);
  });

  test('bogus public addresses', () {
    expect(isBogusPublicAddress('10.10.34.36'), isTrue);
    expect(isBogusPublicAddress('142.250.1.1'), isFalse);
  });

  test('throughput and median', () {
    expect(mbps(1000000, const Duration(seconds: 1)), 8);
    expect(median([3, 1, 2]), 2);
  });
}

void moreTests() {
  test('known injected addresses', () {
    expect(looksInjected('www.google.com', '216.239.38.120'), isTrue);
    expect(
      looksInjected('forcesafesearch.google.com', '216.239.38.120'),
      isFalse,
    );
    expect(looksInjected('x.test', '10.10.34.35'), isTrue);
    expect(looksInjected('x.test', '93.184.216.34'), isFalse);
  });

  test('parses DoH JSON', () {
    expect(
      parseDohAnswer(
        '{"Answer":[{"type":5,"data":"a.b."},{"type":1,"data":"1.2.3.4"}]}',
      ),
      ['1.2.3.4'],
    );
    expect(parseDohAnswer('not json'), isEmpty);
  });

  test('throttle detection', () {
    expect(detectThrottle([10, 9, 8, 7, 1, 1, 1, 1]), isTrue);
    expect(detectThrottle([10, 9, 10, 9, 8, 9, 10, 9]), isFalse);
    expect(detectThrottle([10, 9]), isFalse);
    expect(detectThrottle([10, 9, 8, 7, 0, 0, 0, 0]), isFalse);
  });

  test('closed international IPs are not reported healthy', () {
    final f = diagnose(
      snap([
        site(TargetGroup.domestic, SiteStage.ok),
        site(TargetGroup.international, SiteStage.tcp),
      ], rawIp: true),
    );
    expect(f.any((e) => e.severity == Severity.good), isFalse);
  });

  test('DNS-only block fixable by DoH is explained', () {
    const poisoned = SiteCheck(
      name: 'W',
      host: 'w.test',
      group: TargetGroup.restricted,
      stage: SiteStage.poisoned,
      ip: '10.10.34.36',
      dohIp: '1.2.3.4',
      dohReachable: true,
    );
    final f = diagnose(
      Snapshot(
        network: online,
        sites: [
          site(TargetGroup.domestic, SiteStage.ok),
          site(TargetGroup.international, SiteStage.ok),
          poisoned,
        ],
        takenAt: DateTime(2026),
        encryptedDns: const [
          EncryptedDnsCheck(
            provider: 'Cloudflare',
            kind: 'DoH',
            ok: true,
            ms: 80,
            hint: 'https://1.1.1.1/dns-query',
          ),
        ],
      ),
    );
    expect(f.any((e) => e.title.contains('دستکاری')), isTrue);
    expect(f.any((e) => e.title.contains('با DNS رمزنگاری‌شده')), isTrue);
  });

  test('blocked DoT with working DoH is explained', () {
    final f = diagnose(
      Snapshot(
        network: online,
        sites: [
          site(TargetGroup.domestic, SiteStage.ok),
          site(TargetGroup.international, SiteStage.ok),
        ],
        takenAt: DateTime(2026),
        encryptedDns: const [
          EncryptedDnsCheck(
            provider: 'Cloudflare',
            kind: 'DoH',
            ok: true,
            ms: 80,
            hint: 'h',
          ),
          EncryptedDnsCheck(
            provider: 'Cloudflare',
            kind: 'DoT',
            ok: false,
            hint: 'one.one.one.one',
          ),
        ],
      ),
    );
    expect(f.any((e) => e.title.contains('DoT')), isTrue);
  });
}
