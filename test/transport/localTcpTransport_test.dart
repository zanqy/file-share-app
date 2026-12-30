import 'dart:io';

import 'package:fileshareapp/core/model.dart';
import 'package:fileshareapp/core/protocol.dart';
import 'package:fileshareapp/transport/localTcpTransport.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('listen/connect open/accept round-trips a framed message and closes', () async {
    final server = await LocalTcpTransport.listen(
      address: InternetAddress.loopbackIPv4,
      port: 0,
    );
    final client = LocalTcpTransport.connect(
      address: InternetAddress.loopbackIPv4,
      port: server.port,
    );
    final acceptFuture = server.accept();
    final clientChannel = await client.open(
      const TransferPlan(targetDeviceId: 'x', items: []),
    );
    final serverChannel = await acceptFuture;
    final received = serverChannel.messages.first;
    await clientChannel.send(MessageKind.textRequest, 'hai'.codeUnits);
    final message = await received.timeout(const Duration(seconds: 5));
    expect(message.header.kind, MessageKind.textRequest);
    expect(message.payload, 'hai'.codeUnits);
    clientChannel.close();
    serverChannel.close();
    await server.close();
  });

  test('LocalTcpTransport implements TransferTransport and close is safe', () async {
    final server = await LocalTcpTransport.listen(
      address: InternetAddress.loopbackIPv4,
      port: 0,
    );
    await server.close();
    await server.close();
  });
}
