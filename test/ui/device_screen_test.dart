import 'package:fileshareapp/theme/appTheme.dart';
import 'package:fileshareapp/transport/normalDiscovery.dart';
import 'package:fileshareapp/trust/trustStore.dart';
import 'package:fileshareapp/ui/device_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('DeviceScreen shows confirmation status and toggles trust', (tester) async {
    final store = TrustStore();
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: DeviceScreen(
          devices: const [
            DiscoveredDevice(id: 'dev-1', name: 'HP Teman', address: '192.168.1.5'),
          ],
          trustStore: store,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('HP Teman'), findsOneWidget);
    expect(find.textContaining('Belum dikonfirmasi'), findsOneWidget);

    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(find.textContaining('Dipercaya'), findsOneWidget);
    expect(await store.isTrusted('dev-1'), isTrue);
  });
}
