import 'package:flutter/material.dart';

import '../core/app_theme.dart';
import 'widgets.dart';

/// Share of DNS servers that answered in each saved run, oldest to newest.
class HistoryChart extends StatelessWidget {
  final List<Map<String, dynamic>> history;
  const HistoryChart({super.key, required this.history});

  @override
  Widget build(BuildContext context) {
    final shares = [
      for (final h in history.reversed)
        if (h['tested'] case final int tested when tested > 0)
          ((h['successful'] as num?) ?? 0) / tested,
    ];
    if (shares.length < 2) return const SizedBox.shrink();
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'روند پاسخ‌گویی DNSها',
            style: TextStyle(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 70,
            // Time runs left to right even in the right-to-left app.
            child: Row(
              textDirection: TextDirection.ltr,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (final share in shares)
                  Expanded(
                    child: Container(
                      margin: const EdgeInsets.symmetric(horizontal: 2),
                      height: 4 + 66 * share.clamp(0, 1).toDouble(),
                      color: share >= .7 ? AppTheme.success : AppTheme.warning,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'از چپ (قدیمی) به راست (جدید). اجراها ممکن است روی شبکه‌های متفاوت بوده باشند.',
            style: TextStyle(color: AppTheme.muted(context), fontSize: 10),
          ),
        ],
      ),
    );
  }
}
