import 'package:fileshareapp/core/trashValidator.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('matches exact name after trimming', () {
    expect(isConfirmedPermanentDelete('  foto.jpg  ', 'foto.jpg'), isTrue);
  });

  test('rejects wrong name', () {
    expect(isConfirmedPermanentDelete('foto.jpg', 'foto.png'), isFalse);
    expect(isConfirmedPermanentDelete('FOTO.jpg', 'foto.jpg'), isFalse);
  });

  test('rejects empty input', () {
    expect(isConfirmedPermanentDelete('', 'foto.jpg'), isFalse);
    expect(isConfirmedPermanentDelete('   ', 'foto.jpg'), isFalse);
  });
}
