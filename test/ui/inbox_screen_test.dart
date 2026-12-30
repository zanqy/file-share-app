import 'dart:io';

import 'package:fileshareapp/core/model.dart';
import 'package:fileshareapp/inbox/inboxManager.dart';
import 'package:fileshareapp/theme/appTheme.dart';
import 'package:fileshareapp/ui/inbox_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory tmp;
  late InboxManager manager;
  late List<InboxItem> items;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('fshare-ui-inbox-');
    manager = InboxManager(baseDir: Directory('${tmp.path}/base'));
    await manager.saveItem(
      item: const ShareItem(
        id: 'teks-1',
        name: 'catatan.txt',
        type: ItemType.text,
        text: 'halo dunia',
      ),
      deviceId: 'dev-a',
    );
    items = await manager.itemsFor('dev-a');
  });

  tearDown(() async {
    if (await tmp.exists()) await tmp.delete(recursive: true);
  });

  testWidgets('InboxScreen lists received items and shows text on tap', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: InboxScreen(
          inboxManager: manager,
          initialByDevice: {'dev-a': items},
        ),
      ),
    );
    await tester.pump();

    expect(find.text('catatan.txt'), findsOneWidget);
    await tester.tap(find.text('catatan.txt'));
    await tester.pumpAndSettle();
    expect(find.text('halo dunia'), findsAtLeastNWidgets(1));
  });
}
