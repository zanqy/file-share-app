import 'package:fileshareapp/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('app boots with dark baseline theme', (tester) async {
    await tester.pumpWidget(const FileShareApp(enableDiscovery: false));

    final materialApp = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(materialApp.theme?.brightness, Brightness.dark);
    expect(find.text('FileShare'), findsOneWidget);
  });
}
