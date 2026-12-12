/// Model sesi pengguna, role (Pengelola & Petani), dan daftar Kumbung.
enum UserRole {
  pengelola,
  petani;

  bool get isPengelola => this == UserRole.pengelola;
  bool get isPetani => this == UserRole.petani;

  String get label => isPengelola ? 'Pengelola' : 'Petani';

  String get apiValue => isPengelola ? 'pengelola' : 'petani';

  static UserRole fromApi(String? raw) {
    final normalized = (raw ?? '').trim().toLowerCase();
    if (normalized == 'officer' ||
        normalized == 'admin' ||
        normalized == 'pengelola') {
      return UserRole.pengelola;
    }
    return UserRole.petani;
  }
}

class ManagerInfo {
  final String id;
  final String name;
  final String? phone;
  final int kumbungCount;

  const ManagerInfo({
    required this.id,
    required this.name,
    this.phone,
    this.kumbungCount = 0,
  });

  factory ManagerInfo.fromJson(Map<String, dynamic> json) {
    return ManagerInfo(
      id: json['id']?.toString() ?? '',
      name: json['name']?.toString() ?? 'Pengelola',
      phone: json['phone']?.toString(),
      kumbungCount: (json['kumbung_count'] as num?)?.toInt() ?? 0,
    );
  }
}

class KumbungInfo {
  final String id;
  final String code;
  final String name;
  final String? managerId;
  final bool isPrimary;

  const KumbungInfo({
    required this.id,
    required this.code,
    required this.name,
    this.managerId,
    this.isPrimary = false,
  });

  factory KumbungInfo.fromJson(Map<String, dynamic> json) {
    return KumbungInfo(
      id: json['id']?.toString() ?? '',
      code: json['code']?.toString() ?? '',
      name: json['name']?.toString() ?? 'Kumbung',
      managerId: json['manager_id']?.toString(),
      isPrimary: json['is_primary'] == true,
    );
  }
}

class AuthUser {
  final String id;
  final String name;
  final String? farmerId;
  final UserRole role;
  final String? activeKumbungId;
  final List<KumbungInfo> kumbungs;

  const AuthUser({
    required this.id,
    required this.name,
    this.farmerId,
    required this.role,
    this.activeKumbungId,
    this.kumbungs = const [],
  });

  factory AuthUser.fromJson(Map<String, dynamic> json) {
    final rawKumbungs = json['kumbungs'] as List<dynamic>? ?? const [];
    final kumbungs = rawKumbungs
        .whereType<Map<String, dynamic>>()
        .map(KumbungInfo.fromJson)
        .toList();

    final explicitActive = json['active_kumbung_id']?.toString();
    final fallbackActive = kumbungs.isNotEmpty
        ? (kumbungs.firstWhere((k) => k.isPrimary, orElse: () => kumbungs.first)).id
        : null;

    return AuthUser(
      id: json['id']?.toString() ?? '',
      name: json['name']?.toString() ?? 'Petani',
      farmerId: json['farmer_id']?.toString(),
      role: UserRole.fromApi(json['role']?.toString()),
      activeKumbungId: (explicitActive != null && explicitActive.isNotEmpty)
          ? explicitActive
          : fallbackActive,
      kumbungs: kumbungs,
    );
  }

  KumbungInfo? get activeKumbung {
    if (kumbungs.isEmpty) return null;
    if (activeKumbungId != null) {
      for (final k in kumbungs) {
        if (k.id == activeKumbungId) return k;
      }
    }
    return kumbungs.first;
  }

  AuthUser copyWith({
    String? activeKumbungId,
    bool clearActiveKumbung = false,
    List<KumbungInfo>? kumbungs,
  }) {
    return AuthUser(
      id: id,
      name: name,
      farmerId: farmerId,
      role: role,
      activeKumbungId: clearActiveKumbung
          ? null
          : (activeKumbungId ?? this.activeKumbungId),
      kumbungs: kumbungs ?? this.kumbungs,
    );
  }
}
