import 'models.dart';

/// Turns raw measurements into findings. Pure logic: every finding must be
/// backed by a measurement, and uncertain causes are worded as likely.
List<Finding> diagnose(Snapshot s) {
  final out = <Finding>[];
  final n = s.network;

  if (!n.connected) {
    return const [
      Finding(Severity.critical, 'دستگاه به هیچ شبکه‌ای وصل نیست', 'Android هیچ شبکه فعالی گزارش نمی‌کند.', [
        'Wi‑Fi یا دیتای همراه را روشن کن.',
        'حالت پرواز را بررسی کن.',
      ]),
    ];
  }
  if (n.captivePortal) {
    out.add(const Finding(Severity.critical, 'این شبکه نیاز به ورود دارد', 'Android صفحه ورود (Captive Portal) تشخیص داده است.', [
      'مرورگر را باز کن و در صفحه شبکه وارد شو، سپس دوباره تست بگیر.',
    ]));
  }

  final domestic = s.group(TargetGroup.domestic).toList();
  final international = s.group(TargetGroup.international).toList();
  final restricted = s.group(TargetGroup.restricted).toList();
  final domesticUp = domestic.any((e) => e.ok);
  final internationalUp = international.any((e) => e.ok) || s.rawIpReachable == true;
  final anythingUp = domesticUp || internationalUp || restricted.any((e) => e.ok);

  final gw = s.gatewayPing;
  if (gw != null && gw.answered && (gw.lossPercent >= 20 || (gw.avgMs ?? 0) > 30)) {
    out.add(Finding(Severity.warning, 'ارتباط بین گوشی و مودم ضعیف است', 'پینگ مودم: ${gw.avgMs?.toStringAsFixed(0)} ms، اتلاف ${gw.lossPercent.toStringAsFixed(0)}٪', const [
      'به مودم نزدیک‌تر شو یا مانع‌ها را کم کن.',
      'اگر مودم دو باند دارد، باند دیگر (۲.۴ یا ۵ گیگاهرتز) را امتحان کن.',
      'مودم را یک بار خاموش و روشن کن.',
    ]));
  }
  final signal = n.signalDbm;
  if (n.transport == 'Wi‑Fi' && signal != null && signal < -75) {
    out.add(Finding(Severity.warning, 'سیگنال Wi‑Fi ضعیف است', 'قدرت سیگنال $signal dBm', const ['به مودم نزدیک‌تر شو.']));
  }

  if (!anythingUp) {
    out.add(const Finding(Severity.critical, 'اتصال اینترنت برقرار نیست', 'هیچ‌یک از مقصدهای داخلی و خارجی پاسخ ندادند.', [
      'مودم یا دیتای همراه را قطع و وصل کن.',
      'اعتبار بسته اینترنت را بررسی کن.',
      'اگر VPN روشن است، خاموشش کن و دوباره تست بگیر.',
      'اگر ادامه داشت با پشتیبانی اپراتور تماس بگیر.',
    ]));
  } else if (domesticUp && !internationalUp) {
    out.add(const Finding(Severity.critical, 'فقط سایت‌های داخلی در دسترس‌اند', 'مقصدهای داخلی پاسخ دادند ولی هیچ مسیر بین‌المللی برقرار نشد.', [
      'احتمالاً اختلال یا محدودیت در مسیر بین‌الملل است و تغییر DNS آن را حل نمی‌کند.',
      'یک اپراتور دیگر را امتحان کن تا مشخص شود مشکل فقط از این سرویس‌دهنده است یا نه.',
    ]));
  }

  final dnsBroken = s.sites.where((e) => e.stage == SiteStage.dns).length;
  if (s.rawIpReachable == true && s.sites.isNotEmpty && dnsBroken * 2 > s.sites.length) {
    out.add(Finding(Severity.critical, 'مشکل از DNS است', 'اتصال مستقیم به IP برقرار است ولی نام $dnsBroken مقصد ترجمه نشد.', const [
      'در بخش «تست DNS» سریع‌ترین گزینه پایدار را پیدا کن و در تنظیمات شبکه قرار بده.',
      'اگر Private DNS روشن است، آن را موقتاً روی خودکار یا خاموش بگذار.',
    ]));
  }
  final poisoned = s.sites.where((e) => e.stage == SiteStage.poisoned).toList();
  if (poisoned.isNotEmpty) {
    out.add(Finding(Severity.warning, 'پاسخ DNS دستکاری می‌شود', '${poisoned.map((e) => '${e.name} ← ${e.ip}').join('، ')} (نشانی داخلی به‌جای نشانی واقعی)', const [
      'از Private DNS (تنظیمات Android ← شبکه ← Private DNS) استفاده کن.',
    ]));
  }
  if (s.dnsIntercepted == true) {
    out.add(const Finding(Severity.warning, 'درخواست‌های DNS در مسیر رهگیری می‌شوند', 'به نشانی‌ای که هیچ سرور DNS ندارد (192.0.2.1) پاسخ رسید.', [
      'تغییر DNS معمولی احتمالاً بی‌اثر است، چون شبکه درخواست‌ها را خودش جواب می‌دهد.',
      'Private DNS (رمزنگاری‌شده) را امتحان کن.',
    ]));
  } else if (s.udpDnsWorks == false && anythingUp && dnsBroken > 0) {
    out.add(const Finding(Severity.warning, 'DNS مستقیم روی UDP/53 پاسخ نمی‌دهد', 'درخواست به 1.1.1.1 و 8.8.8.8 بی‌پاسخ ماند.', [
      'از DNSهای داخلی یا Private DNS استفاده کن و در بخش «تست DNS» مقایسه بگیر.',
    ]));
  }

  final interfered = s.sites.where((e) => e.stage == SiteStage.tls).toList();
  if (interfered.isNotEmpty) {
    out.add(Finding(Severity.warning, 'اتصال امن بعضی سایت‌ها قطع می‌شود', '${interfered.map((e) => e.name).join('، ')}: اتصال TCP برقرار شد ولی TLS کامل نشد.', const [
      'این الگو معمولاً نشانه فیلتر بر اساس نام سایت (SNI) است؛ تغییر DNS آن را حل نمی‌کند.',
    ]));
  }
  if (s.sites.any((e) => e.stage == SiteStage.certificate)) {
    out.add(const Finding(Severity.warning, 'گواهی امنیتی نامعتبر دریافت شد', 'گواهی یک یا چند سایت تأیید نشد.', [
      'تاریخ و ساعت گوشی را روی خودکار بگذار.',
      'در این شبکه اطلاعات حساس وارد نکن تا علت مشخص شود.',
    ]));
  }
  final skew = s.clockSkew;
  if (skew != null && skew.inMinutes.abs() >= 5) {
    out.add(Finding(Severity.warning, 'ساعت گوشی اشتباه است', 'اختلاف حدود ${skew.inMinutes.abs()} دقیقه با ساعت سرور', const ['تاریخ و ساعت خودکار را روشن کن.']));
  }

  final ping = s.internetPing;
  if (ping != null && ping.answered) {
    if (ping.lossPercent >= 20) {
      out.add(Finding(Severity.warning, 'اتلاف بسته در مسیر اینترنت', '${ping.lossPercent.toStringAsFixed(0)}٪ از ${ping.sent} پینگ بی‌پاسخ ماند.', const [
        'تست را چند دقیقه بعد تکرار کن.',
        'اگر پینگ مودم سالم است، مشکل از خط یا اپراتور است؛ همین گزارش را برای پشتیبانی بفرست.',
      ]));
    }
    if ((ping.avgMs ?? 0) > 200 || (ping.jitterMs ?? 0) > 40) {
      out.add(Finding(Severity.warning, 'تأخیر بالا یا ناپایدار', 'میانگین ${ping.avgMs?.toStringAsFixed(0)} ms، نوسان ${ping.jitterMs?.toStringAsFixed(0)} ms', const [
        'برای تماس تصویری و بازی، دانلودهای هم‌زمان را متوقف کن.',
        'شبکه دیگری (Wi‑Fi یا دیتا) را مقایسه کن.',
      ]));
    }
  }
  final mtu = s.pathMtu;
  if (mtu != null && mtu < 1400) {
    out.add(Finding(Severity.info, 'MTU مسیر پایین است', 'بزرگ‌ترین بسته بدون تکه‌شدن: $mtu بایت', [
      'اگر بعضی سایت‌ها نیمه‌کاره باز می‌شوند، MTU مودم یا VPN را روی $mtu یا کمتر بگذار.',
    ]));
  }

  final slow = s.sites.where((e) => e.stage == SiteStage.timeout).toList();
  if (slow.isNotEmpty) {
    out.add(Finding(Severity.info, 'پاسخ بعضی سایت‌ها خیلی کند بود', '${slow.map((e) => e.name).join('، ')}: TLS در مهلت تست کامل نشد.', const [
      'علت می‌تواند کندی خط یا اختلال در مسیر باشد؛ دوباره تست بگیر.',
    ]));
  }

  final blocked = restricted.where((e) => !e.ok).toList();
  if (blocked.isNotEmpty && internationalUp) {
    out.add(Finding(Severity.info, '${blocked.length} سرویس در دسترس نیست', blocked.map((e) => e.name).join('، '), const [
      'سایر مسیرهای بین‌المللی کار می‌کنند، پس مشکل مخصوص همین سرویس‌هاست.',
    ]));
  }
  if (n.vpn) {
    out.add(const Finding(Severity.info, 'VPN روشن است', 'همه نتایج مربوط به مسیر VPN است، نه اینترنت مستقیم تو.', ['برای عیب‌یابی خط اصلی، VPN را خاموش کن.']));
  }

  if (!out.any((f) => f.severity == Severity.critical || f.severity == Severity.warning)) {
    out.insert(0, const Finding(Severity.good, 'مشکل مهمی پیدا نشد', 'بررسی‌های انجام‌شده در این لحظه سالم بودند.'));
  }
  out.sort((a, b) => a.severity.index.compareTo(b.severity.index));
  return out;
}
