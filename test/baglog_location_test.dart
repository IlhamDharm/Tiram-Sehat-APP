import 'package:flutter_test/flutter_test.dart';
import 'package:tiram_sehat/features/scan/domain/models/baglog_location.dart';
import 'package:tiram_sehat/features/scan/domain/models/scan_result.dart';
import 'package:tiram_sehat/features/history/domain/models/history_item.dart';

void main() {
  group('BaglogLocation', () {
    test('formats numeric kumbung-rak-baris-kolom codes correctly', () {
      const loc1 = BaglogLocation(kumbung: 1, rak: 2, baris: 3, kolom: 4);
      expect(loc1.code, '1-2-3-4');
      expect(loc1.displayLabel, 'Kumbung 1, Rak 2, Baris 3, Kolom 4');
      expect(loc1.isValid, isTrue);

      const loc2 = BaglogLocation(kumbung: 12, rak: 3, baris: 1, kolom: 25);
      expect(loc2.code, '12-3-1-25');
      expect(loc2.isValid, isTrue);
    });

    test('validates every part must be a positive number', () {
      expect(BaglogLocation.isValidPart(1), isTrue);
      expect(BaglogLocation.isValidPart(99), isTrue);
      expect(BaglogLocation.isValidPart(0), isFalse);
      expect(BaglogLocation.isValidPart(-1), isFalse);

      const invalid = BaglogLocation(kumbung: 1, rak: 0, baris: 3, kolom: 4);
      expect(invalid.isValid, isFalse);
    });

    test('parses valid location codes', () {
      final parsed1 = BaglogLocation.tryParse('1-2-3-4');
      expect(parsed1, isNotNull);
      expect(parsed1!.kumbung, 1);
      expect(parsed1.rak, 2);
      expect(parsed1.baris, 3);
      expect(parsed1.kolom, 4);

      final parsed2 = BaglogLocation.tryParse(' 12-3-1-25 ');
      expect(parsed2, isNotNull);
      expect(parsed2!.kumbung, 12);
      expect(parsed2.rak, 3);
      expect(parsed2.baris, 1);
      expect(parsed2.kolom, 25);

      expect(BaglogLocation.tryParse('A-2-3-4'), isNull);
      expect(BaglogLocation.tryParse('1-2-3'), isNull);
      expect(BaglogLocation.tryParse('1-2-3-0'), isNull);
      expect(BaglogLocation.tryParse('1-2-3-4-5'), isNull);
      expect(BaglogLocation.tryParse('1234'), isNull);
    });

    test(
      'ScanResult.locationCode and HistoryItem.rackLocation use 1-2-3-4',
      () {
        const scan = ScanResult(
          id: 'scan-1',
          diagnosisName: 'Sehat',
          scientificName: '',
          confidence: 0.95,
          infectionLocation: '-',
          severity: ScanSeverity.healthy,
          steps: [],
          rack: '1-2-3-4',
          column: 4,
          location: BaglogLocation(kumbung: 1, rak: 2, baris: 3, kolom: 4),
          scannedAt: 'Baru Saja',
        );
        expect(scan.locationCode, '1-2-3-4');

        const item = HistoryItem(
          id: 'h-1',
          name: 'Baglog Sehat',
          badge: 'Sehat',
          tone: 'success',
          when: 'Baru Saja',
          rack: '1-2-3-4',
          col: 4,
          category: HistorySectionCategory.recovered,
        );
        expect(item.rackLocation, '1-2-3-4');
      },
    );
  });
}
