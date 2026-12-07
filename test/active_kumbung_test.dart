import 'package:flutter_test/flutter_test.dart';
import 'package:tiram_sehat/core/config/active_kumbung.dart';

void main() {
  group('ActiveKumbung', () {
    test('defaults to Kumbung Blok A with number 1', () {
      expect(ActiveKumbung.defaultKumbung.name, 'Kumbung Blok A');
      expect(ActiveKumbung.defaultKumbung.number, 1);
    });

    test('resolves numeric and letter codes to kumbung number', () {
      expect(ActiveKumbung.resolveNumber(code: '1'), 1);
      expect(ActiveKumbung.resolveNumber(code: '3'), 3);
      expect(ActiveKumbung.resolveNumber(code: 'A'), 1);
      expect(ActiveKumbung.resolveNumber(code: 'B'), 2);
      expect(ActiveKumbung.resolveNumber(code: 'C'), 3);
      expect(ActiveKumbung.resolveNumber(code: '', name: 'Kumbung Blok B'), 2);
    });

    test('parses primary kumbung from user login payload', () {
      final kumbung = ActiveKumbung.fromUserJson({
        'id': 'u-1',
        'kumbungs': [
          {'id': 'k-1', 'code': 'A', 'name': 'Kumbung Blok A', 'is_primary': false},
          {'id': 'k-2', 'code': 'B', 'name': 'Kumbung Blok B', 'is_primary': true},
        ],
      });

      expect(kumbung.id, 'k-2');
      expect(kumbung.code, 'B');
      expect(kumbung.name, 'Kumbung Blok B');
      expect(kumbung.number, 2);
    });
  });
}
