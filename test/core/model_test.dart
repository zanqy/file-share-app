import 'package:fileshareapp/core/model.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ShareItem', () {
    test('constructs a file item', () {
      final item = ShareItem(
        id: '1',
        name: 'foto.jpg',
        type: ItemType.image,
        sizeBytes: 1024,
        uri: Uri.parse('file:///tmp/foto.jpg'),
      );
      expect(item.id, '1');
      expect(item.name, 'foto.jpg');
      expect(item.type, ItemType.image);
      expect(item.sizeBytes, 1024);
      expect(item.uri, Uri.parse('file:///tmp/foto.jpg'));
    });

    test('constructs a text item', () {
      const item = ShareItem(
        id: '2',
        name: 'pesan.txt',
        type: ItemType.text,
        text: 'halo',
      );
      expect(item.text, 'halo');
      expect(item.sizeBytes, isNull);
    });

    test('validates good items', () {
      final file = ShareItem(
        id: '1',
        name: 'lagu.mp3',
        type: ItemType.music,
        sizeBytes: 2048,
        uri: Uri.parse('file:///tmp/lagu.mp3'),
      );
      file.validate();
      const text = ShareItem(
        id: '2',
        name: 'pesan.txt',
        type: ItemType.text,
        text: 'halo',
      );
      text.validate();
    });

    test('rejects empty name, zero size, and unsafe names', () {
      expect(
        () => ShareItem(
          id: '1',
          name: '   ',
          type: ItemType.file,
          sizeBytes: 10,
          uri: Uri.parse('file:///tmp/a'),
        ).validate(),
        throwsArgumentError,
      );
      expect(
        () => ShareItem(
          id: '1',
          name: 'kosong.txt',
          type: ItemType.file,
          sizeBytes: 0,
          uri: Uri.parse('file:///tmp/kosong.txt'),
        ).validate(),
        throwsArgumentError,
      );
      expect(
        () => ShareItem(
          id: '1',
          name: '../jahat.txt',
          type: ItemType.file,
          sizeBytes: 10,
          uri: Uri.parse('file:///tmp/jahat.txt'),
        ).validate(),
        throwsArgumentError,
      );
      expect(
        () => const ShareItem(
          id: '1',
          name: 'a/b.txt',
          type: ItemType.file,
          sizeBytes: 10,
        ).validate(),
        throwsArgumentError,
      );
      expect(
        () => const ShareItem(
          id: '1',
          name: 'pesan.txt',
          type: ItemType.text,
        ).validate(),
        throwsArgumentError,
      );
    });
  });

  test('TransferPlan holds items and target', () {
    const item = ShareItem(
      id: '1',
      name: 'video.mp4',
      type: ItemType.video,
      sizeBytes: 100,
    );
    const plan = TransferPlan(items: [item], targetDeviceId: 'dev-1');
    expect(plan.items, [item]);
    expect(plan.targetDeviceId, 'dev-1');
  });

  test('ItemType has all five kinds', () {
    expect(ItemType.values, [
      ItemType.file,
      ItemType.image,
      ItemType.video,
      ItemType.music,
      ItemType.text,
    ]);
  });
}
