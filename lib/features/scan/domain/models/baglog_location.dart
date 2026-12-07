/// Kode lokasi baglog dengan format `<KUMBUNG>-<RAK>-<BARIS>-<KOLOM>`.
///
/// Kumbung mengikuti kumbung aktif yang ditempati, rak dan kolom berupa angka,
/// dan baris berupa huruf kapital (`A`-`Z`), misal:
/// - `1-2-A-4` (Kumbung `1`, Rak `2`, Baris `A`, Kolom `4`)
class BaglogLocation {
  final int kumbung;
  final int rak;
  final String baris;
  final int kolom;

  const BaglogLocation({
    required this.kumbung,
    required this.rak,
    required this.baris,
    required this.kolom,
  });

  /// Pola huruf baris (`A`-`Z`).
  static final RegExp barisPattern = RegExp(r'^[A-Z]$');

  /// Pola kode lengkap `<KUMBUNG>-<RAK>-<BARIS>-<KOLOM>`, misal `1-2-A-4` atau `A-2-A-4`.
  static final RegExp codePattern = RegExp(
    r'^([1-9]\d*|[A-Za-z])-([1-9]\d*)-([A-Za-z])-([1-9]\d*)$',
  );

  static bool isValidPart(int value) => value >= 1;

  static bool isValidBaris(String value) =>
      barisPattern.hasMatch(value.trim().toUpperCase());

  String get normalizedBaris => baris.trim().toUpperCase();

  /// Konversi huruf baris (`A` -> 1, `B` -> 2, ...) untuk kompatibilitas kolom integer.
  int get barisNumber {
    final norm = normalizedBaris;
    if (norm.length == 1) {
      final unit = norm.codeUnitAt(0);
      if (unit >= 65 && unit <= 90) return unit - 64;
    }
    return 1;
  }

  bool get isValid =>
      isValidPart(kumbung) &&
      isValidPart(rak) &&
      isValidBaris(baris) &&
      isValidPart(kolom);

  /// Kode lokasi lengkap, misal `1-2-A-4`.
  String get code => '$kumbung-$rak-$normalizedBaris-$kolom';

  /// Kode lokasi tanpa nomor kumbung, misal `2-A-4`.
  String get rakBarisKolomCode => '$rak-$normalizedBaris-$kolom';

  /// Label deskriptif untuk tampilan detail.
  String get displayLabel =>
      'Kumbung $kumbung, Rak $rak, Baris $normalizedBaris, Kolom $kolom';

  /// Mengurai string kode lokasi seperti `1-2-A-4` atau `A-2-A-4`.
  /// Mengembalikan `null` jika format tidak sesuai.
  static BaglogLocation? tryParse(String raw) {
    final match = codePattern.firstMatch(raw.trim());
    if (match == null) return null;

    final rawKumbung = match.group(1)!.toUpperCase();
    int? kumbung = int.tryParse(rawKumbung);
    if (kumbung == null && rawKumbung.length == 1) {
      final unit = rawKumbung.codeUnitAt(0);
      if (unit >= 65 && unit <= 90) {
        kumbung = unit - 64;
      }
    }
    final rak = int.tryParse(match.group(2)!);
    final baris = match.group(3)!.toUpperCase();
    final kolom = int.tryParse(match.group(4)!);
    if (kumbung == null || rak == null || kolom == null) {
      return null;
    }

    return BaglogLocation(
      kumbung: kumbung,
      rak: rak,
      baris: baris,
      kolom: kolom,
    );
  }

  /// Mengurai kode lokasi serta memastikan seluruh bagian valid.
  static BaglogLocation? tryParseValid(String raw) {
    final parsed = tryParse(raw);
    if (parsed == null || !parsed.isValid) return null;
    return parsed;
  }

  @override
  String toString() => code;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is BaglogLocation &&
          runtimeType == other.runtimeType &&
          kumbung == other.kumbung &&
          rak == other.rak &&
          normalizedBaris == other.normalizedBaris &&
          kolom == other.kolom;

  @override
  int get hashCode => Object.hash(kumbung, rak, normalizedBaris, kolom);
}
