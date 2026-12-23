// ignore_for_file: deprecated_member_use

import 'package:flutter/material.dart';
import '../../core/app_theme.dart';

class SettingsPage extends StatelessWidget {
  final int samples;
  final ThemeMode themeMode;
  final Future<void> Function(int) onSamplesChanged;
  final ValueChanged<ThemeMode> onThemeChanged;
  final Future<void> Function() onClearHistory;
  const SettingsPage({
    super.key,
    required this.samples,
    required this.themeMode,
    required this.onSamplesChanged,
    required this.onThemeChanged,
    required this.onClearHistory,
  });

  @override
  Widget build(BuildContext context) {
    final text = AppTheme.text(context);
    final muted = AppTheme.muted(context);
    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 22, 20, 30),
        children: [
          Text('تنظیمات', style: AppTheme.displayStyle(size: 30, color: text)),
          const SizedBox(height: 18),
          _item(
            context,
            Icons.timer_outlined,
            'تعداد نمونه‌ها',
            '$samples درخواست برای هر DNS',
            () => _samplesDialog(context),
          ),
          _item(
            context,
            Icons.palette_outlined,
            'ظاهر برنامه',
            'تاریک، روشن یا هماهنگ با سیستم',
            () => _themeDialog(context),
          ),
          _item(
            context,
            Icons.delete_sweep_outlined,
            'پاک کردن تاریخچه',
            'حذف نتایج ذخیره‌شده قبلی',
            () => _clearHistory(context),
          ),
          _item(
            context,
            Icons.route_rounded,
            'روش اندازه‌گیری',
            'هر عدد چگونه اندازه‌گیری می‌شود',
            () => _methodDialog(context),
          ),
          _item(
            context,
            Icons.info_outline_rounded,
            'درباره NetScope',
            'نسخه 2.2.0 • ابزار تشخیص شبکه',
            () => _about(context),
          ),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppTheme.card(context),
              borderRadius: BorderRadius.circular(18),
            ),
            child: Text(
              'همه اندازه‌گیری‌ها روی همین دستگاه و اتصال فعلی انجام می‌شوند. برای IP عمومی و تست سرعت از سرویس Cloudflare استفاده می‌شود.',
              style: TextStyle(color: muted, fontSize: 11, height: 1.7),
            ),
          ),
        ],
      ),
    );
  }

  Widget _item(
    BuildContext context,
    IconData icon,
    String title,
    String subtitle,
    VoidCallback action,
  ) => Container(
    margin: const EdgeInsets.only(bottom: 10),
    child: Material(
      color: AppTheme.card(context),
      borderRadius: BorderRadius.circular(18),
      child: ListTile(
        onTap: action,
        leading: Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            color: AppTheme.primary.withValues(alpha: .10),
            borderRadius: BorderRadius.circular(13),
          ),
          child: Icon(icon, color: AppTheme.primaryBright),
        ),
        title: Text(
          title,
          style: TextStyle(
            color: AppTheme.text(context),
            fontWeight: FontWeight.w700,
          ),
        ),
        subtitle: Text(
          subtitle,
          style: TextStyle(color: AppTheme.subtle(context), fontSize: 10),
        ),
        trailing: Icon(
          Icons.chevron_left_rounded,
          color: AppTheme.subtle(context),
        ),
      ),
    ),
  );

  Future<void> _samplesDialog(BuildContext context) async {
    var value = samples;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setLocal) => AlertDialog(
          title: const Text('تعداد نمونه‌ها'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '$value درخواست برای هر DNS',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              Slider(
                min: 3,
                max: 10,
                divisions: 7,
                value: value.toDouble(),
                onChanged: (v) => setLocal(() => value = v.round()),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('انصراف'),
            ),
            FilledButton(
              onPressed: () {
                onSamplesChanged(value);
                Navigator.pop(dialogContext);
              },
              child: const Text('ذخیره'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _themeDialog(BuildContext context) async {
    var selected = themeMode;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setLocal) => AlertDialog(
          title: const Text('ظاهر برنامه'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              RadioListTile<ThemeMode>(
                value: ThemeMode.dark,
                groupValue: selected,
                onChanged: (v) {
                  if (v != null) {
                    setLocal(() => selected = v);
                    onThemeChanged(v);
                    Navigator.pop(dialogContext);
                  }
                },
                title: const Text('تاریک'),
              ),
              RadioListTile<ThemeMode>(
                value: ThemeMode.light,
                groupValue: selected,
                onChanged: (v) {
                  if (v != null) {
                    setLocal(() => selected = v);
                    onThemeChanged(v);
                    Navigator.pop(dialogContext);
                  }
                },
                title: const Text('روشن'),
              ),
              RadioListTile<ThemeMode>(
                value: ThemeMode.system,
                groupValue: selected,
                onChanged: (v) {
                  if (v != null) {
                    setLocal(() => selected = v);
                    onThemeChanged(v);
                    Navigator.pop(dialogContext);
                  }
                },
                title: const Text('هماهنگ با سیستم'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _clearHistory(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('پاک کردن تاریخچه؟'),
        content: const Text('تمام نتایج ذخیره‌شده قبلی حذف می‌شوند.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('انصراف'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('پاک کردن'),
          ),
        ],
      ),
    );
    if (ok == true) await onClearHistory();
  }

  void _methodDialog(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Directionality(
          textDirection: TextDirection.rtl,
          child: Text('روش اندازه‌گیری'),
        ),
        content: const Directionality(
          textDirection: TextDirection.rtl,
          child: SingleChildScrollView(
            child: Text(
              '''• عیب‌یابی
برای هر سایت مراحل DNS، اتصال TCP پورت 443 و TLS جداگانه بررسی می‌شود. علت‌ها از همین نتایج نتیجه‌گیری می‌شوند و جاهایی که قطعی نیستند «احتمالاً» نوشته شده است.

• پینگ و MTU
با ابزار ping خود Android. اگر مقصد ICMP را جواب ندهد، اتلاف گزارش نمی‌شود.

• رهگیری DNS
درخواست به 192.0.2.1 فرستاده می‌شود که نباید هیچ پاسخی بدهد.

• DNS رمزنگاری‌شده
DoH با اتصال مستقیم به IP (بدون SNI) و DoT با نام‌میزبان، مثل Private DNS اندروید. اگر DNS سیستم جعلی یا خراب باشد، همان سایت از طریق DoH دوباره بررسی می‌شود تا معلوم شود فقط DNS مسدود است یا اتصال هم.

• تست سرعت
چهار اتصال هم‌زمان به speed.cloudflare.com؛ ثانیه‌های آغازین کنار گذاشته می‌شوند.

• تست DNS
درخواست مستقیم UDP/53. تأخیر، نوسان و اتلاف فقط مربوط به نشانی Primary است. نتیجه می‌تواند تحت تأثیر کش DNS باشد.''',
              textAlign: TextAlign.right,
              style: TextStyle(height: 1.8),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('بستن'),
          ),
        ],
      ),
    );
  }

  void _about(BuildContext context) => showAboutDialog(
    context: context,
    applicationName: 'NetScope',
    applicationVersion: '2.2.0',
    applicationLegalese: 'Android-first DNS & Network Diagnostics',
    children: const [
      SizedBox(height: 12),
      Directionality(
        textDirection: TextDirection.rtl,
        child: Text(
          '''NetScope یک ابزار متن‌باز برای سنجش DNS، پایداری شبکه و قابلیت اتصال است. این پروژه برای ارائه یک تصویر شفاف و قابل‌اندازه‌گیری از وضعیت اتصال کاربر ساخته شده است.

ساخته‌شده با ❤️ توسط Gtrezabrm''',
          textAlign: TextAlign.right,
        ),
      ),
    ],
  );
}
