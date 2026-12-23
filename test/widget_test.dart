import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:netscope/presentation/app.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('app builds with the five tabs', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(
      NetScopeApp(themeMode: ThemeMode.dark, onThemeChanged: (_) {}),
    );
    await tester.pump();
    expect(find.text('عیب‌یابی'), findsWidgets);
    expect(find.text('سرعت'), findsOneWidget);
    // Dispose the app so its periodic network timer is cancelled.
    await tester.pumpWidget(const SizedBox());
  });
}
