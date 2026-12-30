import 'dart:convert';
import 'dart:typed_data';

import 'package:fileshareapp/transport/normalDiscovery.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('encode/parse discovery packet round-trips', () {
    final packet = encodeDiscoveryPacket('dev-1', 'HP Gudang');
    final devices = parseDiscoveryPacket(packet);
    expect(devices, hasLength(1));
    expect(devices.single.id, 'dev-1');
    expect(devices.single.name, 'HP Gudang');
  });

  test('packet is utf8 json with id and name', () {
    final packet = encodeDiscoveryPacket('abc', 'Nama');
    final bytes = packet.buffer.asUint8List(
      packet.offsetInBytes,
      packet.lengthInBytes,
    );
    final json = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
    expect(json['id'], 'abc');
    expect(json['name'], 'Nama');
  });

  test('parse returns empty for garbage or empty bytes', () {
    expect(parseDiscoveryPacket(ByteData(0)), isEmpty);
    final garbage = ByteData.sublistView(Uint8List.fromList(utf8.encode('bukan json')));
    expect(parseDiscoveryPacket(garbage), isEmpty);
    final incomplete = ByteData.sublistView(Uint8List.fromList(utf8.encode('{"id":"x"}')));
    expect(parseDiscoveryPacket(incomplete), isEmpty);
    final wrongTypes = ByteData.sublistView(
      Uint8List.fromList(utf8.encode('{"id":1,"name":null}')),
    );
    expect(parseDiscoveryPacket(wrongTypes), isEmpty);
  });
}
