import '../auth/auth_session.dart';

/// Informasi kumbung yang sedang ditempati / aktif digunakan oleh petani.
class ActiveKumbung {
  final String id;
  final String code;
  final String name;

  const ActiveKumbung({
    required this.id,
    required this.code,
    required this.name,
  });

  static const ActiveKumbung defaultKumbung = ActiveKumbung(
    id: '',
    code: 'A',
    name: 'Kumbung Blok A',
  );

  /// Nomor kumbung (>= 1) untuk format kode lokasi `<KUMBUNG>-<RAK>-<BARIS>-<KOLOM>`.
  int get number => resolveNumber(code: code, name: name);

  static int resolveNumber({required String code, String name = ''}) {
    final cleanCode = code.trim().toUpperCase();
    final direct = int.tryParse(cleanCode);
    if (direct != null && direct >= 1) return direct;

    if (cleanCode.length == 1) {
      final unit = cleanCode.codeUnitAt(0);
      if (unit >= 65 && unit <= 90) {
        return unit - 64;
      }
    }

    final digitInCode = RegExp(r'[1-9]\d*').firstMatch(cleanCode);
    if (digitInCode != null) {
      final parsed = int.tryParse(digitInCode.group(0)!);
      if (parsed != null && parsed >= 1) return parsed;
    }

    final cleanName = name.trim().toUpperCase();
    final digitInName = RegExp(r'[1-9]\d*').firstMatch(cleanName);
    if (digitInName != null) {
      final parsed = int.tryParse(digitInName.group(0)!);
      if (parsed != null && parsed >= 1) return parsed;
    }

    final blokLetter = RegExp(r'BLOK\s+([A-Z])\b').firstMatch(cleanName);
    if (blokLetter != null) {
      return blokLetter.group(1)!.codeUnitAt(0) - 64;
    }

    return 1;
  }

  static ActiveKumbung fromUserJson(Map<String, dynamic> userJson) {
    final rawList = userJson['kumbungs'];
    if (rawList is List && rawList.isNotEmpty) {
      Map<String, dynamic>? selected;
      for (final entry in rawList) {
        if (entry is Map<String, dynamic>) {
          selected ??= entry;
          if (entry['is_primary'] == true) {
            selected = entry;
            break;
          }
        }
      }
      if (selected != null) {
        final code = selected['code']?.toString().trim() ?? 'A';
        final rawName = selected['name']?.toString().trim() ?? '';
        return ActiveKumbung(
          id: selected['id']?.toString() ?? '',
          code: code.isNotEmpty ? code : 'A',
          name: rawName.isNotEmpty ? rawName : 'Kumbung $code',
        );
      }
    }
    return defaultKumbung;
  }

  static ActiveKumbung fromAuthUser(AuthUser user, {String? activeKumbungId}) {
    final targetId = activeKumbungId ?? user.activeKumbungId;
    KumbungInfo? selected;
    if (user.kumbungs.isNotEmpty) {
      if (targetId != null && targetId.isNotEmpty) {
        for (final k in user.kumbungs) {
          if (k.id == targetId) {
            selected = k;
            break;
          }
        }
      }
      selected ??= user.activeKumbung;
    }
    if (selected == null) return defaultKumbung;
    final code = selected.code.trim();
    final rawName = selected.name.trim();
    return ActiveKumbung(
      id: selected.id,
      code: code.isNotEmpty ? code : 'A',
      name: rawName.isNotEmpty ? rawName : 'Kumbung ${code.isNotEmpty ? code : 'A'}',
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ActiveKumbung &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          code == other.code &&
          name == other.name;

  @override
  int get hashCode => Object.hash(id, code, name);
}
