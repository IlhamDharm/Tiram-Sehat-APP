import 'package:flutter_test/flutter_test.dart';
import 'package:tiram_sehat/features/scan/domain/models/baglog_location.dart';
import 'package:tiram_sehat/features/scan/domain/models/scan_result.dart';
import 'package:tiram_sehat/features/history/domain/models/history_item.dart';

void main() {
  group('BaglogLocation', () {
    test('formats kumbung-rak-baris(letter)-kolom codes correctly', () {
      const loc1 = BaglogLocation(kumbung: 1, rak: 2, baris: 'a', kolom: 4);
      expect(loc1.code, '1-2-A-4');
      expect(loc1.rakBarisKolomCode, '2-A-4');
      expect(loc1.barisNumber, 1);
      expect(loc1.displayLabel, 'Kumbung 1, Rak 2, Baris A, Kolom 4');
      expect(loc1.isValid, isTrue);

      const loc2 = BaglogLocation(kumbung: 12, rak: 3, baris: 'C', kolom: 25);
      expect(loc2.code, '12-3-C-25');
      expect(loc2.barisNumber, 3);
      expect(loc2.isValid, isTrue);
    });

    test('validates rak & kolom as positive ints and baris as single A-Z letter', () {
      expect(BaglogLocation.isValidPart(1), isTrue);
      expect(BaglogLocation.isValidPart(99), isTrue);
      expect(BaglogLocation.isValidPart(0), isFalse);
      expect(BaglogLocation.isValidPart(-1), isFalse);

      expect(BaglogLocation.isValidBaris('A'), isTrue);
      expect(BaglogLocation.isValidBaris('z'), isTrue);
      expect(BaglogLocation.isValidBaris(''), isFalse);
      expect(BaglogLocation.isValidBaris('1'), isFalse);
      expect(BaglogLocation.isValidBaris('AA'), isFalse);

      const invalid = BaglogLocation(kumbung: 1, rak: 0, baris: 'A', kolom: 4);
      expect(invalid.isValid, isFalse);
    });

    test('parses valid location codes with letter or numeric kumbung', () {
      final parsed1 = BaglogLocation.tryParse('1-2-A-4');
      expect(parsed1, isNotNull);
      expect(parsed1!.kumbung, 1);
      expect(parsed1.rak, 2);
      expect(parsed1.baris, 'A');
      expect(parsed1.kolom, 4);

      final parsed2 = BaglogLocation.tryParse(' A-3-c-25 ');
      expect(parsed2, isNotNull);
      expect(parsed2!.kumbung, 1);
      expect(parsed2.rak, 3);
      expect(parsed2.baris, 'C');
      expect(parsed2.kolom, 25);

      expect(BaglogLocation.tryParse('1-2-3-4'), isNull);
      expect(BaglogLocation.tryParse('1-2-A'), isNull);
      expect(BaglogLocation.tryParse('1-2-A-0'), isNull);
      expect(BaglogLocation.tryParse('1-2-AA-4'), isNull);
      expect(BaglogLocation.tryParse('12A4'), isNull);
    });

    test(
      'ScanResult.locationCode uses 1-2-A-4 and HistoryItem.rackLocation uses 2-A-4',
      () {
        const scan = ScanResult(
          id: 'scan-1',
          diagnosisName: 'Sehat',
          scientificName: '',
          confidence: 0.95,
          infectionLocation: '-',
          severity: ScanSeverity.healthy,
          steps: [],
          rack: '1-2-A-4',
          column: 4,
          location: BaglogLocation(kumbung: 1, rak: 2, baris: 'A', kolom: 4),
          scannedAt: 'Baru Saja',
        );
        expect(scan.locationCode, '1-2-A-4');

        const item = HistoryItem(
          id: 'h-1',
          name: 'Baglog Sehat',
          badge: 'Sehat',
          tone: 'success',
          when: 'Baru Saja',
          rack: '1-2-A-4',
          col: 4,
          category: HistorySectionCategory.recovered,
        );
        expect(item.rackLocation, '2-A-4');
      },
    );
  });
}
