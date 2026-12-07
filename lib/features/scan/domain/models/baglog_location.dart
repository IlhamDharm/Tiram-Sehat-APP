/// Kode lokasi baglog dengan format `<KUMBUNG>-<RAK>-<BARIS>-<KOLOM>`.
///
/// Seluruh bagian berupa angka dan diisi manual oleh pengguna, misal:
/// - `1-2-3-4` (Kumbung `1`, Rak `2`, Baris `3`, Kolom `4`)
class BaglogLocation {
  final int kumbung;
  final int rak;
  final int baris;
  final int kolom;

  const BaglogLocation({
    required this.kumbung,
    required this.rak,
    required this.baris,
    required this.kolom,
  });

  /// Pola kode lengkap `<KUMBUNG>-<RAK>-<BARIS>-<KOLOM>`, misal `1-2-3-4`.
  static final RegExp codePattern = RegExp(
    r'^([1-9]\d*)-([1-9]\d*)-([1-9]\d*)-([1-9]\d*)$',
  );

  static bool isValidPart(int value) => value >= 1;

  bool get isValid =>
      isValidPart(kumbung) &&
      isValidPart(rak) &&
      isValidPart(baris) &&
      isValidPart(kolom);

  /// Kode lokasi lengkap, misal `1-2-3-4`.
  String get code => '$kumbung-$rak-$baris-$kolom';

  /// Label deskriptif untuk tampilan detail.
  String get displayLabel =>
      'Kumbung $kumbung, Rak $rak, Baris $baris, Kolom $kolom';

  /// Mengurai string kode lokasi seperti `1-2-3-4`.
  /// Mengembalikan `null` jika format tidak sesuai.
  static BaglogLocation? tryParse(String raw) {
    final match = codePattern.firstMatch(raw.trim());
    if (match == null) return null;

    final kumbung = int.tryParse(match.group(1)!);
    final rak = int.tryParse(match.group(2)!);
    final baris = int.tryParse(match.group(3)!);
    final kolom = int.tryParse(match.group(4)!);
    if (kumbung == null || rak == null || baris == null || kolom == null) {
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
          baris == other.baris &&
          kolom == other.kolom;

  @override
  int get hashCode => Object.hash(kumbung, rak, baris, kolom);
}
