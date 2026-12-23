import 'models.dart';
import 'report_text.dart';

/// Turns raw measurements into findings. Pure logic: every finding must be
/// backed by a measurement, and uncertain causes are worded as likely.
List<Finding> diagnose(Snapshot s) {
  final out = <Finding>[];
  final n = s.network;

  if (!n.connected) {
    return const [
      Finding(
        Severity.critical,
        'دستگاه به هیچ شبکه‌ای وصل نیست',
        'Android هیچ شبکه فعالی گزارش نمی‌کند.',
        ['Wi‑Fi یا دیتای همراه را روشن کن.', 'حالت پرواز را بررسی کن.'],
      ),
    ];
  }
  if (n.captivePortal) {
    out.add(
      const Finding(
        Severity.critical,
        'این شبکه نیاز به ورود دارد',
        'Android صفحه ورود (Captive Portal) تشخیص داده است.',
        ['مرورگر را باز کن و در صفحه شبکه وارد شو، سپس دوباره تست بگیر.'],
      ),
    );
  }

  final domestic = s.group(TargetGroup.domestic).toList();
  final international = s.group(TargetGroup.international).toList();
  final restricted = s.group(TargetGroup.restricted).toList();
  final domesticUp = domestic.any((e) => e.ok);
  // Only completed TLS handshakes count: a raw TCP connect can succeed while
  // DPI kills the TLS connection that follows.
  final internationalUp =
      international.any((e) => e.ok) || restricted.any((e) => e.ok);
  final anythingUp = domesticUp || internationalUp || s.rawIpReachable == true;
  // International failures are "just DNS" only if encrypted DNS got through.
  final intlDnsOnly =
      international.isNotEmpty &&
      international.every(
        (e) => e.stage == SiteStage.dns || e.stage == SiteStage.poisoned,
      ) &&
      international.any((e) => e.dohReachable == true);

  final gw = s.gatewayPing;
  if (gw != null &&
      gw.answered &&
      (gw.lossPercent >= 20 || (gw.avgMs ?? 0) > 30)) {
    out.add(
      Finding(
        Severity.warning,
        'ارتباط بین گوشی و مودم ضعیف است',
        'پینگ مودم: ${gw.avgMs?.toStringAsFixed(0)} ms، اتلاف ${gw.lossPercent.toStringAsFixed(0)}٪',
        const [
          'به مودم نزدیک‌تر شو یا مانع‌ها را کم کن.',
          'اگر مودم دو باند دارد، باند دیگر (۲.۴ یا ۵ گیگاهرتز) را امتحان کن.',
          'مودم را یک بار خاموش و روشن کن.',
        ],
      ),
    );
  }
  final signal = n.signalDbm;
  if (n.transport == 'Wi‑Fi' && signal != null && signal < -75) {
    out.add(
      Finding(
        Severity.warning,
        'سیگنال Wi‑Fi ضعیف است',
        'قدرت سیگنال $signal dBm',
        const ['به مودم نزدیک‌تر شو.'],
      ),
    );
  }

  if (!anythingUp) {
    out.add(
      const Finding(
        Severity.critical,
        'اتصال اینترنت برقرار نیست',
        'هیچ‌یک از مقصدهای داخلی و خارجی پاسخ ندادند.',
        [
          'مودم یا دیتای همراه را قطع و وصل کن.',
          'اعتبار بسته اینترنت را بررسی کن.',
          'اگر VPN روشن است، خاموشش کن و دوباره تست بگیر.',
          'اگر ادامه داشت با پشتیبانی اپراتور تماس بگیر.',
        ],
      ),
    );
  } else if (domesticUp && !internationalUp && !intlDnsOnly) {
    out.add(
      const Finding(
        Severity.critical,
        'فقط سایت‌های داخلی در دسترس‌اند',
        'مقصدهای داخلی پاسخ دادند ولی اتصال امن به هیچ سایت بین‌المللی کامل نشد.',
        [
          'احتمالاً اختلال یا محدودیت در مسیر بین‌الملل است و تغییر DNS آن را حل نمی‌کند.',
          'یک اپراتور دیگر را امتحان کن تا مشخص شود مشکل فقط از این سرویس‌دهنده است یا نه.',
        ],
      ),
    );
  }
  if (international.isNotEmpty &&
      international.every((e) => e.stage == SiteStage.tcp)) {
    out.add(
      const Finding(
        Severity.warning,
        'اتصال به IP سایت‌های خارجی بریده می‌شود',
        'DNS درست جواب داد ولی اتصال TCP به هیچ‌کدام از مقصدهای بین‌المللی برقرار نشد.',
        [
          'این الگو یعنی مسدودسازی در سطح IP یا مسیر است؛ تغییر DNS کمکی نمی‌کند.',
        ],
      ),
    );
  }

  final dnsBroken = s.sites.where((e) => e.stage == SiteStage.dns).length;
  if (s.rawIpReachable == true &&
      s.sites.isNotEmpty &&
      dnsBroken * 2 > s.sites.length) {
    out.add(
      Finding(
        Severity.critical,
        'مشکل از DNS است',
        'اتصال مستقیم به IP برقرار است ولی نام $dnsBroken مقصد ترجمه نشد.',
        const [
          'در بخش «تست DNS» سریع‌ترین گزینه پایدار را پیدا کن.',
          'اگر Private DNS روشن است، آن را موقتاً روی خودکار یا خاموش بگذار.',
        ],
      ),
    );
  }

  // DNS tampering, and whether encrypted DNS gets around it.
  final dnsBlocked = s.sites
      .where((e) => e.stage == SiteStage.poisoned || e.stage == SiteStage.dns)
      .toList();
  final poisoned = s.sites.where((e) => e.stage == SiteStage.poisoned).toList();
  final dohWorks = s.encryptedDns.any((e) => e.kind == 'DoH' && e.ok);
  final dotWorks = s.encryptedDns.any((e) => e.kind == 'DoT' && e.ok);
  if (poisoned.isNotEmpty) {
    final names = poisoned.map((e) => '${e.name} ← ${e.ip}').join('، ');
    final googleStatic = poisoned.any((e) => e.ip == '216.239.38.120');
    out.add(
      Finding(
        Severity.warning,
        'پاسخ DNS دستکاری می‌شود',
        '$names. پاسخ مشکوک است (نشانی خصوصی، یا از فهرست نشانی‌های تزریقی مستند‌شده در ایران، یا نشانی‌ای که با DoH نخواند)${googleStatic ? ' (۲۱۶.۲۳۹.۳۸.۱۲۰ نشانی تزریق‌شده برای دامنه‌های گوگل است؛ اگر شبکه‌ات SafeSearch اجباری ندارد، یعنی دست‌کاری)' : ''}.',
        [
          if (dotWorks)
            'برای همه برنامه‌ها: تنظیمات ← شبکه ← Private DNS و نام‌میزبان یکی از ارائه‌دهنده‌های DoT در دسترس را وارد کن.',
          if (dohWorks)
            'فقط برای مرورگر: Chrome یا Firefox ← Secure DNS ← سفارشی، و یکی از نشانی‌های DoH بخش «DNS رمزنگاری‌شده». برنامه‌های دیگر (مثل تلگرام) از آن استفاده نمی‌کنند.',
          if (!dohWorks && !dotWorks)
            'DNS رمزنگاری‌شده هم در دسترس نبود؛ برای این سایت‌ها فقط ابزار عبور از فیلتر کمک می‌کند.',
        ],
      ),
    );
  }
  final intlNoName = international
      .where(
        (e) =>
            (e.stage == SiteStage.dns || e.stage == SiteStage.poisoned) &&
            e.dohReachable != true,
      )
      .toList();
  if (intlNoName.isNotEmpty) {
    out.add(
      Finding(
        Severity.warning,
        'نام سایت‌های خارجی درست ترجمه نمی‌شود',
        '${intlNoName.map((e) => e.name).join('، ')}: DNS سیستم جواب نداد یا نشانی مشکوک داد و از راه DoH هم نتیجه‌ای نبود.',
        const [
          'DNS رمزنگاری‌شده را در بخش پایین بررسی کن؛ اگر آن هم مسدود است، فقط ابزار عبور از فیلتر کمک می‌کند.',
        ],
      ),
    );
  }
  final fixable = dnsBlocked.where((e) => e.dohReachable == true).toList();
  final deeper = dnsBlocked.where((e) => e.dohReachable == false).toList();
  if (fixable.isNotEmpty) {
    out.add(
      Finding(
        Severity.info,
        'با DNS رمزنگاری‌شده به این سایت‌ها می‌رسی',
        fixable.map((e) => e.name).join('، '),
        const [
          'مسدودسازی آن‌ها فقط در DNS بود و اتصال بعد از گرفتن IP درست کار کرد.',
          'این فقط برنامه‌هایی را درست می‌کند که از DNS امن استفاده کنند (Private DNS سیستم یا مرورگر).',
        ],
      ),
    );
  }
  if (deeper.isNotEmpty) {
    out.add(
      Finding(
        Severity.warning,
        'مسدودسازی فقط DNS نیست',
        '${deeper.map((e) => e.name).join('، ')}: حتی با IP درست از DoH هم اتصال امن کامل نشد.',
        const [
          'علاوه بر DNS، IP یا نام سایت (SNI) هم مسدود است و تغییر DNS به‌تنهایی کافی نیست.',
        ],
      ),
    );
  }
  if (s.dnsIntercepted == true) {
    out.add(
      const Finding(
        Severity.warning,
        'درخواست‌های DNS در مسیر رهگیری می‌شوند',
        'به نشانی‌ای که هیچ سرور DNS ندارد (192.0.2.1) پاسخ رسید.',
        [
          'تغییر DNS معمولی احتمالاً بی‌اثر است، چون شبکه درخواست‌ها را خودش جواب می‌دهد.',
          'DNS رمزنگاری‌شده را امتحان کن.',
        ],
      ),
    );
  } else if (s.udpDnsWorks == false && anythingUp && dnsBlocked.isNotEmpty) {
    out.add(
      const Finding(
        Severity.warning,
        'DNS مستقیم روی UDP/53 پاسخ نمی‌دهد',
        'درخواست به 1.1.1.1 و 8.8.8.8 بی‌پاسخ ماند.',
        ['از DNS رمزنگاری‌شده استفاده کن و در بخش «تست DNS» مقایسه بگیر.'],
      ),
    );
  }

  // Encrypted DNS: Android's Private DNS only speaks DoT, which is often
  // blocked where DoH still works.
  if (s.encryptedDns.isNotEmpty && anythingUp) {
    if (!dohWorks && !dotWorks) {
      out.add(
        const Finding(
          Severity.warning,
          'DNS رمزنگاری‌شده مسدود است',
          'هیچ‌یک از DoH و DoT برای Cloudflare، Google و Quad9 جواب نداد.',
          [
            'تنها راه پوشاندن DNS، عبور کل ترافیک از یک ابزار عبور از فیلتر است.',
          ],
        ),
      );
    } else if (dohWorks && !dotWorks) {
      out.add(
        const Finding(
          Severity.info,
          'Private DNS اندروید (DoT) جواب نمی‌دهد، DoH در دسترس است',
          'پورت ۸۵۳ احتمالاً مسدود است.',
          ['به‌جای Private DNS، DNS امن مرورگر (DoH) را روشن کن.'],
        ),
      );
    } else if (!dohWorks && dotWorks) {
      out.add(
        const Finding(
          Severity.info,
          'DoH مسدود ولی DoT باز است',
          'Private DNS اندروید می‌تواند کار کند.',
          ['نام‌میزبان یکی از DoTهای در دسترس را در Private DNS بگذار.'],
        ),
      );
    }
  }

  final interfered = s.sites.where((e) => e.stage == SiteStage.tls).toList();
  if (interfered.isNotEmpty) {
    out.add(
      Finding(
        Severity.warning,
        'اتصال امن بعضی سایت‌ها قطع می‌شود',
        '${interfered.map((e) => e.name).join('، ')}: اتصال TCP برقرار شد ولی TLS کامل نشد.',
        const [
          'این الگو معمولاً نشانه فیلتر بر اساس نام سایت (SNI) است؛ تغییر DNS آن را حل نمی‌کند.',
        ],
      ),
    );
  }
  if (s.sites.any((e) => e.stage == SiteStage.certificate)) {
    out.add(
      const Finding(
        Severity.warning,
        'گواهی امنیتی نامعتبر دریافت شد',
        'گواهی یک یا چند سایت تأیید نشد.',
        [
          'تاریخ و ساعت گوشی را روی خودکار بگذار.',
          'در این شبکه اطلاعات حساس وارد نکن تا علت مشخص شود.',
        ],
      ),
    );
  }
  final skew = s.clockSkew;
  if (skew != null && skew.inMinutes.abs() >= 5) {
    out.add(
      Finding(
        Severity.warning,
        'ساعت گوشی اشتباه است',
        'اختلاف حدود ${skew.inMinutes.abs()} دقیقه با ساعت سرور',
        const ['تاریخ و ساعت خودکار را روشن کن.'],
      ),
    );
  }

  final ping = s.internetPing;
  if (ping != null && ping.answered) {
    if (ping.lossPercent >= 20) {
      out.add(
        Finding(
          Severity.warning,
          'اتلاف بسته در مسیر اینترنت',
          '${ping.lossPercent.toStringAsFixed(0)}٪ از ${ping.sent} پینگ بی‌پاسخ ماند.',
          const [
            'تست را چند دقیقه بعد تکرار کن.',
            'اگر پینگ مودم سالم است، مشکل از خط یا اپراتور است؛ همین گزارش را برای پشتیبانی بفرست.',
          ],
        ),
      );
    }
    if ((ping.avgMs ?? 0) > 200 || (ping.jitterMs ?? 0) > 40) {
      out.add(
        Finding(
          Severity.warning,
          'تأخیر بالا یا ناپایدار',
          'میانگین ${ping.avgMs?.toStringAsFixed(0)} ms، نوسان ${ping.jitterMs?.toStringAsFixed(0)} ms',
          const [
            'برای تماس تصویری و بازی، دانلودهای هم‌زمان را متوقف کن.',
            'شبکه دیگری (Wi‑Fi یا دیتا) را مقایسه کن.',
          ],
        ),
      );
    }
  }
  final mtu = s.pathMtu;
  if (mtu != null && mtu < 1400) {
    out.add(
      Finding(
        Severity.info,
        'MTU مسیر پایین است',
        'بزرگ‌ترین بسته بدون تکه‌شدن: $mtu بایت',
        [
          'اگر بعضی سایت‌ها نیمه‌کاره باز می‌شوند، MTU مودم یا VPN را روی $mtu یا کمتر بگذار.',
        ],
      ),
    );
  }

  final slow = s.sites.where((e) => e.stage == SiteStage.timeout).toList();
  if (slow.isNotEmpty) {
    final many = slow.length >= 2;
    out.add(
      Finding(
        many ? Severity.warning : Severity.info,
        many ? 'TLS چند سایت بی‌پاسخ می‌ماند' : 'TLS یک سایت بی‌پاسخ ماند',
        '${slow.map((e) => e.name).join('، ')}: اتصال TCP برقرار شد ولی بعد از دو تلاش پاسخ TLS نیامد.',
        const [
          'یا خط خیلی کند است یا اتصال امن در مسیر بی‌صدا حذف می‌شود (در بعضی اپراتورها گزارش شده).',
          'تست را روی شبکه دیگری هم بگیر تا مشخص شود.',
        ],
      ),
    );
  }

  final blocked = restricted.where((e) => !e.ok).toList();
  if (blocked.isNotEmpty && internationalUp) {
    out.add(
      Finding(
        Severity.info,
        '${blocked.length} سرویس در دسترس نیست',
        blocked.map((e) => e.name).join('، '),
        const [
          'سایر مسیرهای بین‌المللی کار می‌کنند، پس مشکل مخصوص همین سرویس‌هاست.',
        ],
      ),
    );
  }
  if (n.vpn) {
    out.add(
      const Finding(
        Severity.info,
        'VPN روشن است',
        'همه نتایج مربوط به مسیر VPN است و بررسی مستقیم IP و DNS انجام نشد.',
        ['برای عیب‌یابی خط اصلی، VPN را خاموش کن و دوباره تست بگیر.'],
      ),
    );
  }

  if (!out.any(
    (f) => f.severity == Severity.critical || f.severity == Severity.warning,
  )) {
    final failing = [
      ...domestic,
      ...international,
    ].where((e) => !e.ok).toList();
    if (failing.isNotEmpty) {
      out.add(
        Finding(
          Severity.warning,
          'بعضی سایت‌ها باز نمی‌شوند',
          failing.map((e) => '${e.name}: ${stageLabel(e.stage)}').join('، '),
          const [
            'دوباره تست بگیر؛ اگر تکرار شد، مشکل از مسیر یا خود سایت است.',
          ],
        ),
      );
    } else {
      out.insert(
        0,
        const Finding(
          Severity.good,
          'مشکل مهمی پیدا نشد',
          'بررسی‌های انجام‌شده در این لحظه سالم بودند.',
        ),
      );
    }
  }
  out.sort((a, b) => a.severity.index.compareTo(b.severity.index));
  return out;
}
