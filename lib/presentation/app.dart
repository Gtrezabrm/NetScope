import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../core/app_theme.dart';
import 'shell.dart';

class NetScopeApp extends StatelessWidget {
  final ThemeMode themeMode;
  final ValueChanged<ThemeMode> onThemeChanged;
  const NetScopeApp({
    super.key,
    required this.themeMode,
    required this.onThemeChanged,
  });

  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    title: 'NetScope',
    theme: AppTheme.light(),
    darkTheme: AppTheme.dark(),
    themeMode: themeMode,
    locale: const Locale('fa'),
    builder: (context, child) {
      final dark = Theme.of(context).brightness == Brightness.dark;
      final icons = dark ? Brightness.light : Brightness.dark;
      return AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarIconBrightness: icons,
          systemNavigationBarColor: Colors.transparent,
          systemNavigationBarDividerColor: Colors.transparent,
          systemNavigationBarIconBrightness: icons,
          systemNavigationBarContrastEnforced: false,
        ),
        child: Directionality(textDirection: TextDirection.rtl, child: child!),
      );
    },
    home: Directionality(
      textDirection: TextDirection.rtl,
      child: AppShell(themeMode: themeMode, onThemeChanged: onThemeChanged),
    ),
  );
}
