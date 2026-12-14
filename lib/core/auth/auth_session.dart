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

  Map<String, dynamic> toJson() => {
    'id': id,
    'code': code,
    'name': name,
    'manager_id': managerId,
    'is_primary': isPrimary,
  };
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

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'farmer_id': farmerId,
    'role': role.apiValue,
    'active_kumbung_id': activeKumbungId,
    'kumbungs': kumbungs.map((k) => k.toJson()).toList(),
  };
}

/// Sesi autentikasi persisten yang disimpan di penyimpanan lokal perangkat.
class PersistedAuthSession {
  final String? accessToken;
  final String? refreshToken;
  final AuthUser user;
  final String? activeKumbungId;
  final bool isOffline;

  const PersistedAuthSession({
    this.accessToken,
    this.refreshToken,
    required this.user,
    this.activeKumbungId,
    this.isOffline = false,
  });

  bool get isValid =>
      isOffline ||
      (accessToken != null && accessToken!.isNotEmpty) ||
      (refreshToken != null && refreshToken!.isNotEmpty);

  Map<String, dynamic> toJson() => {
    'access_token': accessToken,
    'refresh_token': refreshToken,
    'user': user.toJson(),
    'active_kumbung_id': activeKumbungId,
    'is_offline': isOffline,
  };

  static PersistedAuthSession? tryFromJson(Map<String, dynamic> json) {
    final rawUser = json['user'];
    if (rawUser is! Map<String, dynamic>) return null;

    final user = AuthUser.fromJson(rawUser);
    final rawAccess = json['access_token']?.toString();
    final rawRefresh = json['refresh_token']?.toString();
    final rawActiveKumbung = json['active_kumbung_id']?.toString();
    final isOffline = json['is_offline'] == true;

    final session = PersistedAuthSession(
      accessToken: (rawAccess != null && rawAccess.isNotEmpty) ? rawAccess : null,
      refreshToken: (rawRefresh != null && rawRefresh.isNotEmpty)
          ? rawRefresh
          : null,
      user: user,
      activeKumbungId:
          (rawActiveKumbung != null && rawActiveKumbung.isNotEmpty)
          ? rawActiveKumbung
          : user.activeKumbungId,
      isOffline: isOffline,
    );

    return session.isValid ? session : null;
  }
}
