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
    expect(find.text('Tambah file'), findsOneWidget);
  });

  testWidgets('adding a text item lists it before sending', (tester) async {
    tester.view.physicalSize = const Size(400, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: const HomeScreen(enableDiscovery: false),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    await tester.tap(find.text('Tulis pesan'));
    await tester.pump();

    await tester.enterText(find.byType(TextField), 'halo dari sini');
    await tester.tap(find.text('Tambah teks'));
    await tester.pump();

    expect(find.text('pesan-1.txt'), findsOneWidget);
    expect(find.textContaining('halo dari sini'), findsOneWidget);
  });
}
