import 'models.dart';

String stageLabel(SiteStage stage) => switch (stage) {
  SiteStage.ok => 'در دسترس',
  SiteStage.dns => 'خطای DNS',
  SiteStage.poisoned => 'پاسخ DNS جعلی',
  SiteStage.tcp => 'اتصال TCP برقرار نشد',
  SiteStage.tls => 'قطع در TLS',
  SiteStage.timeout => 'بدون پاسخ در مهلت TLS',
  SiteStage.certificate => 'گواهی نامعتبر',
};

String pingLabel(PingStats? p) {
  if (p == null) return 'اندازه‌گیری نشد';
  if (!p.answered) return 'بدون پاسخ ICMP';
  return '${p.avgMs?.toStringAsFixed(0)} ms • نوسان ${p.jitterMs?.toStringAsFixed(0)} ms • اتلاف ${p.lossPercent.toStringAsFixed(0)}٪';
}

String yesNo(bool? v) => v == null ? 'اندازه‌گیری نشد' : (v ? 'بله' : 'خیر');

/// Label/value rows shared by the screen and the copyable report.
const _hidden = 'حذف‌شده از گزارش';

List<(String, String)> connectionRows(Snapshot s, {bool includeIp = true}) {
  final n = s.network;
  final id = s.identity;
  return [
    ('نوع شبکه', n.vpn ? '${n.transport} + VPN' : n.transport),
    (
      'IP عمومی',
      !includeIp
          ? _hidden
          : id == null
          ? 'دریافت نشد'
          : '${id.ip}${id.country == null ? '' : ' (${id.country})'}${id.warp ? ' • WARP' : ''}',
    ),
    ('کشور IP', id?.country ?? '—'),
    ('سرور Cloudflare', id?.edge ?? '—'),
    ('IP محلی', includeIp ? (n.ipv4 ?? '—') : _hidden),
    ('مودم / Gateway', includeIp ? (n.gateway ?? '—') : _hidden),
    ('DNS سیستم', n.dnsServers.isEmpty ? '—' : n.dnsLabel),
    ('Private DNS', n.privateDns ?? 'غیرفعال'),
    ('پینگ مودم', pingLabel(s.gatewayPing)),
    ('پینگ اینترنت', pingLabel(s.internetPing)),
    ('IPv6 بین‌المللی', yesNo(s.ipv6Reachable)),
    ('DNS مستقیم UDP', yesNo(s.udpDnsWorks)),
    ('رهگیری DNS', yesNo(s.dnsIntercepted)),
    ('MTU مسیر', s.pathMtu?.toString() ?? 'اندازه‌گیری نشد'),
    ('MTU رابط', n.mtu?.toString() ?? '—'),
    ('سیگنال', n.signalDbm == null ? '—' : '${n.signalDbm} dBm'),
  ];
}

List<(String, String)> encryptedDnsRows(Snapshot s) => [
  for (final e in s.encryptedDns)
    (
      '${e.kind} ${e.provider}',
      e.ok
          ? 'در دسترس (${e.ms} ms)'
          : 'ناموفق${e.note == null ? '' : ' — ${e.note}'}',
    ),
];

String buildReport(
  Snapshot s,
  List<Finding> findings, {
  bool includeIp = true,
}) {
  final b = StringBuffer('گزارش NetScope — ${s.takenAt.toIso8601String()}\n\n');
  for (final f in findings) {
    b.writeln('• ${f.title}: ${f.evidence}');
    for (final a in f.actions) {
      b.writeln('  - $a');
    }
  }
  b.writeln();
  for (final (label, value) in connectionRows(s, includeIp: includeIp)) {
    b.writeln('$label: $value');
  }
  for (final (label, value) in encryptedDnsRows(s)) {
    b.writeln('$label: $value');
  }
  b.writeln();
  for (final site in s.sites) {
    // Forged or resolved site addresses are public data, not the user's IP.
    final doh = site.dohReachable == null
        ? ''
        : (site.dohReachable!
              ? ' • با DoH باز می‌شود'
              : ' • با DoH هم باز نمی‌شود');
    b.writeln(
      '${site.name} (${site.host}): ${stageLabel(site.stage)}${site.ip == null ? '' : ' • ${site.ip}'}$doh',
    );
  }
  return b.toString();
}
