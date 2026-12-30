import 'package:fileshareapp/theme/appTheme.dart';
import 'package:fileshareapp/ui/home_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('HomeScreen shows mode switch and Kirim button', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: const HomeScreen(enableDiscovery: false),
      ),
    );
    await tester.pump();

    expect(find.text('FileShare'), findsOneWidget);
    expect(find.text('Normal'), findsOneWidget);
    expect(find.text('Kilat'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Kirim'), findsOneWidget);
    expect(find.text('Pilih file'), findsOneWidget);
  });

  testWidgets('adding a text item lists it before sending', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: const HomeScreen(enableDiscovery: false),
      ),
    );
    await tester.pump();

    await tester.enterText(find.byType(TextField), 'halo dari sini');
    await tester.tap(find.text('Tambah teks'));
    await tester.pump();

    expect(find.text('pesan-1.txt'), findsOneWidget);
    expect(find.textContaining('halo dari sini'), findsOneWidget);
  });
}
