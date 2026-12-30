import 'dart:io';

import 'package:fileshareapp/core/model.dart';
import 'package:fileshareapp/inbox/inboxManager.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory tmp;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('fshare-inbox-');
  });

  tearDown(() async {
    if (await tmp.exists()) await tmp.delete(recursive: true);
  });

  test('saveItem then itemsFor returns saved file and text items', () async {
    final sourceFile = File('${tmp.path}/foto.jpg');
    await sourceFile.writeAsBytes([1, 2, 3, 4]);
    final baseDir = Directory('${tmp.path}/base');
    final manager = InboxManager(baseDir: baseDir);

    final fileItem = ShareItem(
      id: 'foto-1',
      name: 'foto.jpg',
      type: ItemType.image,
      sizeBytes: 4,
      uri: sourceFile.uri,
    );
    await manager.saveItem(item: fileItem, deviceId: 'dev-a');
    await manager.saveItem(
      item: const ShareItem(
        id: 'teks-1',
        name: 'pesan.txt',
        type: ItemType.text,
        text: 'halo dari dev-a',
      ),
      deviceId: 'dev-a',
    );

    final items = await manager.itemsFor('dev-a');
    expect(items, hasLength(2));
    final savedFile = items.firstWhere((e) => e.id == 'foto-1');
    expect(savedFile.name, 'foto.jpg');
    expect(savedFile.uri, isNotNull);
    expect(await File.fromUri(savedFile.uri!).readAsBytes(), [1, 2, 3, 4]);
    final savedText = items.firstWhere((e) => e.id == 'teks-1');
    expect(savedText.text, 'halo dari dev-a');
    expect(savedText.uri, isNull);
    expect(await manager.itemsFor('dev-lain'), isEmpty);
  });

  test('moveToTrash removes from inbox and puts item in trash', () async {
    final sourceFile = File('${tmp.path}/lagu.mp3');
    await sourceFile.writeAsBytes([5, 6, 7]);
    final manager = InboxManager(baseDir: Directory('${tmp.path}/base'));
    await manager.saveItem(
      item: ShareItem(
        id: 'lagu-1',
        name: 'lagu.mp3',
        type: ItemType.music,
        sizeBytes: 3,
        uri: sourceFile.uri,
      ),
      deviceId: 'dev-a',
    );

    expect(await manager.itemsFor('dev-a'), hasLength(1));
    await manager.moveToTrash('lagu-1');
    expect(await manager.itemsFor('dev-a'), isEmpty);
    final trash = await manager.trashItems();
    expect(trash, hasLength(1));
    expect(trash.single.name, 'lagu.mp3');
  });

  test('isConfirmedPermanentDelete follows the model validator', () async {
    final manager = InboxManager(baseDir: Directory('${tmp.path}/base'));
    expect(await manager.isConfirmedPermanentDelete(' foto.jpg ', 'foto.jpg'), isTrue);
    expect(await manager.isConfirmedPermanentDelete('salah.jpg', 'foto.jpg'), isFalse);
    expect(await manager.isConfirmedPermanentDelete('', 'foto.jpg'), isFalse);
  });

  test('deletePermanently only deletes with exact confirmed name', () async {
    final manager = InboxManager(baseDir: Directory('${tmp.path}/base'));
    await manager.saveItem(
      item: const ShareItem(
        id: 'teks-1',
        name: 'catatan.txt',
        type: ItemType.text,
        text: 'isi',
      ),
      deviceId: 'dev-a',
    );
    await manager.moveToTrash('teks-1');
    expect(await manager.deletePermanently('teks-1', 'salah.txt'), isFalse);
    expect(await manager.trashItems(), hasLength(1));
    expect(await manager.deletePermanently('teks-1', 'catatan.txt'), isTrue);
    expect(await manager.trashItems(), isEmpty);
  });
}
