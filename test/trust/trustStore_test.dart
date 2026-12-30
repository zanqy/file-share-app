import 'package:fileshareapp/trust/trustStore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('default trust is false', () async {
    final store = TrustStore();
    expect(await store.isTrusted('dev-1'), isFalse);
    expect(await store.trustedDeviceIds(), isEmpty);
  });

  test('setTrusted true/false persists and lists devices', () async {
    final store = TrustStore();
    await store.setTrusted('dev-1', true);
    await store.setTrusted('dev-2', true);
    expect(await store.isTrusted('dev-1'), isTrue);
    expect(await store.isTrusted('dev-2'), isTrue);
    expect(await store.trustedDeviceIds(), ['dev-1', 'dev-2']);
    await store.setTrusted('dev-1', false);
    expect(await store.isTrusted('dev-1'), isFalse);
    expect(await store.trustedDeviceIds(), ['dev-2']);
  });
}
