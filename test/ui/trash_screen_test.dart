import 'dart:io';

import 'package:fileshareapp/inbox/inboxManager.dart';
import 'package:fileshareapp/theme/appTheme.dart';
import 'package:fileshareapp/ui/trash_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeInboxManager extends InboxManager {
  _FakeInboxManager({required super.baseDir, required this.items});

  final List<InboxItem> items;

  @override
  Future<List<InboxItem>> trashItems() async => List.of(items);

  @override
  Future<bool> isConfirmedPermanentDelete(String entered, String actual) async {
    return entered.trim().isNotEmpty && entered.trim() == actual;
  }

  @override
  Future<bool> deletePermanently(String id, String enteredName) async {
    final item = items.where((e) => e.id == id).firstOrNull;
    if (item == null) return false;
    if (enteredName.trim() != item.name) return false;
    items.removeWhere((e) => e.id == id);
    return true;
  }

  @override
  Future<void> restoreFromTrash(String id) async {
    items.removeWhere((e) => e.id == id);
  }
}

void main() {
  late Directory tmp;
  late _FakeInboxManager manager;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('fshare-ui-trash-');
    manager = _FakeInboxManager(
      baseDir: Directory('${tmp.path}/base'),
      items: [
        const InboxItem(
          id: 'teks-1',
          name: 'catatan.txt',
          uri: null,
          text: 'isi',
        ),
      ],
    );
  });

  tearDown(() async {
    if (await tmp.exists()) await tmp.delete(recursive: true);
  });

  testWidgets('permanent delete requires typing the exact file name', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: TrashScreen(
          inboxManager: manager,
          initialItems: List.of(manager.items),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('catatan.txt'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, 'Hapus permanen'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'salah.txt');
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.widgetWithText(FilledButton, 'Hapus permanen'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Nama tidak cocok'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'catatan.txt');
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.widgetWithText(FilledButton, 'Hapus permanen'),
      ),
    );
    await tester.pumpAndSettle();
    expect(await manager.trashItems(), isEmpty);
    expect(find.text('catatan.txt'), findsNothing);
  });
}
