import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import '../core/app_theme.dart';

/// Panels below this widget are drawn as glass.
class GlassScope extends InheritedWidget {
  const GlassScope({super.key, required super.child});

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<GlassScope>() != null;

  @override
  bool updateShouldNotify(GlassScope oldWidget) => false;
}

class Panel extends StatelessWidget {
  final Widget child;
  final Color? accent;
  const Panel({super.key, required this.child, this.accent});

  // Material (not a coloured box) so ListTiles and buttons inside show ink.
  @override
  Widget build(BuildContext context) =>
      GlassScope.of(context) ? _glass(context) : _solid(context);

  Widget _glass(BuildContext context) => GlassContainer.card(
    width: double.infinity,
    margin: const EdgeInsets.only(bottom: 12),
    padding: EdgeInsets.zero,
    useOwnLayer: true,
    quality: GlassQuality.standard,
    child: Material(
      type: MaterialType.transparency,
      shape: accent == null
          ? null
          : RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(color: accent!.withValues(alpha: .5)),
            ),
      child: Padding(padding: const EdgeInsets.all(16), child: child),
    ),
  );

  Widget _solid(BuildContext context) => Container(
    width: double.infinity,
    margin: const EdgeInsets.only(bottom: 12),
    child: Material(
      color: AppTheme.card(context),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(
          color:
              accent?.withValues(alpha: .35) ??
              Theme.of(context).colorScheme.outline.withValues(alpha: .10),
        ),
      ),
      child: Padding(padding: const EdgeInsets.all(16), child: child),
    ),
  );
}

class PageTitle extends StatelessWidget {
  final String title;
  final String subtitle;
  const PageTitle(this.title, this.subtitle, {super.key});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: AppTheme.displayStyle(size: 30, color: AppTheme.text(context)),
        ),
        const SizedBox(height: 4),
        Text(
          subtitle,
          style: TextStyle(
            color: AppTheme.muted(context),
            fontSize: 12,
            height: 1.6,
          ),
        ),
      ],
    ),
  );
}

/// Label on the right, left-to-right value (IPs, numbers) on the left.
class InfoRow extends StatelessWidget {
  final String label;
  final String value;
  const InfoRow(this.label, this.value, {super.key});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 112,
          child: Text(
            label,
            style: TextStyle(color: AppTheme.muted(context), fontSize: 11),
          ),
        ),
        Expanded(
          child: SelectableText(
            value,
            textAlign: TextAlign.left,
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
          ),
        ),
      ],
    ),
  );
}
