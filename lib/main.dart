import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'data/app_storage.dart';
import 'presentation/app.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  await LiquidGlassWidgets.initialize();
  LicenseRegistry.addLicense(() async* {
    for (final name in ['Vazirmatn', 'Lalezar']) {
      yield LicenseEntryWithLineBreaks([
        name,
      ], await rootBundle.loadString('assets/fonts/OFL-$name.txt'));
    }
  });
  final storage = AppStorage();
  final theme = await storage.loadTheme();
  runApp(
    LiquidGlassWidgets.wrap(
      brightnessResolver: Theme.maybeBrightnessOf,
      child: _Root(initialTheme: theme, storage: storage),
    ),
  );
}

class _Root extends StatefulWidget {
  final String initialTheme;
  final AppStorage storage;
  const _Root({required this.initialTheme, required this.storage});
  @override
  State<_Root> createState() => _RootState();
}

class _RootState extends State<_Root> {
  late ThemeMode mode = _parse(widget.initialTheme);

  ThemeMode _parse(String value) {
    switch (value) {
      case 'light':
        return ThemeMode.light;
      case 'system':
        return ThemeMode.system;
      case 'dark':
        return ThemeMode.dark;
      default:
        return ThemeMode.system;
    }
  }

  @override
  Widget build(BuildContext context) => NetScopeApp(
    themeMode: mode,
    onThemeChanged: (value) async {
      setState(() => mode = value);
      final stored = value == ThemeMode.light
          ? 'light'
          : value == ThemeMode.system
          ? 'system'
          : 'dark';
      await widget.storage.saveTheme(stored);
    },
  );
}
