import 'package:networking/networking.dart';
import 'package:test/test.dart';

void main() {
  test('networking smoke test', () {
    expect(networkingVersion, equals('0.0.1'));
  });
}
