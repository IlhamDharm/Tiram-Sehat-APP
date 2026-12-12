import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../core/network/api_providers.dart';
import '../../core/theme/tokens.dart';
import 'manage_farmers_screen.dart';

/// Menampilkan menu Profil pengguna (untuk Pengelola & Petani):
/// - Info akun & role
/// - Ganti Password / PIN (semua role)
/// - Kelola Akun Petani (khusus Pengelola)
/// - Panduan Fitur Aplikasi (semua role)
/// - Logout (semua role)
Future<void> showProfileBottomSheet({
  required BuildContext context,
  required WidgetRef ref,
  required VoidCallback onLogoutConfirm,
  VoidCallback? onReplayTour,
}) async {
  final user = ref.read(currentUserProvider);
  final role = ref.read(userRoleProvider);

  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: AppColors.bg,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (ctx) {
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 42,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.surfaceInset,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  Container(
                    width: 52,
                    height: 52,
                    decoration: const BoxDecoration(
                      color: AppColors.primary100,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      role.isPengelola
                          ? Icons.admin_panel_settings_rounded
                          : Icons.agriculture_rounded,
                      color: AppColors.primary800,
                      size: 26,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          user?.name ?? 'Pengguna TiramSehat',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.primary800,
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Text(
                                role.label,
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                            if (user?.farmerId != null &&
                                user!.farmerId!.isNotEmpty) ...[
                              const SizedBox(width: 8),
                              Text(
                                'ID: ${user.farmerId}',
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 12,
                                  color: AppColors.textMuted,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              const Divider(height: 1),
              const SizedBox(height: 8),

              // 1. Ganti Password / PIN (Semua Role)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: _menuIcon(Icons.lock_reset_rounded, AppColors.primary800),
                title: Text(
                  'Ganti Password / PIN',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
                subtitle: Text(
                  'Ubah PIN keamanan akun Anda',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 12,
                    color: AppColors.textMuted,
                  ),
                ),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () {
                  Navigator.of(ctx).pop();
                  _openChangePinDialog(context, ref);
                },
              ),

              // 2. Kelola Akun Petani (Khusus Role Pengelola)
              if (role.isPengelola)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: _menuIcon(
                    Icons.groups_rounded,
                    AppColors.primary600,
                  ),
                  title: Text(
                    'Kelola Akun Petani',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  subtitle: Text(
                    'Daftar & kelola akun petani di bawah naungan Anda',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 12,
                      color: AppColors.textMuted,
                    ),
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () {
                    Navigator.of(ctx).pop();
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => const ManageFarmersScreen(),
                      ),
                    );
                  },
                ),

              // 3. Panduan Fitur Aplikasi (Semua Role)
              if (onReplayTour != null)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: _menuIcon(
                    Icons.explore_outlined,
                    AppColors.primary800,
                  ),
                  title: Text(
                    'Panduan Fitur Aplikasi',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  subtitle: Text(
                    'Ulangi panduan interaktif untuk ${role.label}',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 12,
                      color: AppColors.textMuted,
                    ),
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () {
                    Navigator.of(ctx).pop();
                    onReplayTour();
                  },
                ),

              // 4. Logout (Semua Role)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: _menuIcon(
                  Icons.logout_rounded,
                  AppColors.danger600,
                  bgColor: AppColors.danger100,
                ),
                title: Text(
                  'Keluar (Logout)',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.danger600,
                  ),
                ),
                subtitle: Text(
                  'Akhiri sesi dan kembali ke halaman masuk',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 12,
                    color: AppColors.textMuted,
                  ),
                ),
                trailing: const Icon(
                  Icons.chevron_right_rounded,
                  color: AppColors.danger600,
                ),
                onTap: () {
                  Navigator.of(ctx).pop();
                  onLogoutConfirm();
                },
              ),
            ],
          ),
        ),
      );
    },
  );
}

Widget _menuIcon(
  IconData icon,
  Color color, {
  Color bgColor = AppColors.primary100,
}) {
  return Container(
    width: 40,
    height: 40,
    decoration: BoxDecoration(
      color: bgColor,
      borderRadius: BorderRadius.circular(12),
    ),
    child: Icon(icon, color: color, size: 20),
  );
}

Future<void> _openChangePinDialog(BuildContext context, WidgetRef ref) async {
  final oldPinCtrl = TextEditingController();
  final newPinCtrl = TextEditingController();
  final confirmCtrl = TextEditingController();
  String? errorMsg;

  final changed = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setDialogState) => AlertDialog(
        backgroundColor: AppColors.bg,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.card),
        ),
        title: Text(
          'Ganti Password / PIN',
          style: GoogleFonts.plusJakartaSans(
            fontSize: 17,
            fontWeight: FontWeight.w700,
            color: AppColors.textPrimary,
          ),
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: oldPinCtrl,
                obscureText: true,
                keyboardType: TextInputType.number,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(8),
                ],
                decoration: const InputDecoration(
                  labelText: 'PIN Saat Ini',
                  hintText: 'Masukkan PIN lama',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: newPinCtrl,
                obscureText: true,
                keyboardType: TextInputType.number,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(8),
                ],
                decoration: const InputDecoration(
                  labelText: 'PIN Baru (4–8 angka)',
                  hintText: 'Masukkan PIN baru',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: confirmCtrl,
                obscureText: true,
                keyboardType: TextInputType.number,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(8),
                ],
                decoration: const InputDecoration(
                  labelText: 'Konfirmasi PIN Baru',
                  hintText: 'Ulangi PIN baru',
                ),
              ),
              if (errorMsg != null) ...[
                const SizedBox(height: 10),
                Text(
                  errorMsg!,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.danger600,
                  ),
                ),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Batal'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.primary800),
            onPressed: () async {
              final oldPin = oldPinCtrl.text.trim();
              final newPin = newPinCtrl.text.trim();
              final conf = confirmCtrl.text.trim();
              if (oldPin.length < 4 || newPin.length < 4) {
                setDialogState(() => errorMsg = 'PIN minimal 4 angka.');
                return;
              }
              if (newPin != conf) {
                setDialogState(() => errorMsg = 'Konfirmasi PIN baru tidak cocok.');
                return;
              }
              final api = ref.read(apiClientProvider);
              if (!api.hasToken) {
                setDialogState(
                  () => errorMsg = 'Login ke server diperlukan untuk mengganti PIN.',
                );
                return;
              }
              try {
                final res = await api.patch(
                  '/api/v1/auth/pin',
                  body: {'current_pin': oldPin, 'new_pin': newPin},
                );
                if (res.error != null) {
                  setDialogState(() => errorMsg = res.error!.message);
                  return;
                }
                if (ctx.mounted) Navigator.of(ctx).pop(true);
              } catch (_) {
                setDialogState(
                  () => errorMsg = 'Tidak dapat terhubung ke server. Coba lagi nanti.',
                );
              }
            },
            child: const Text('Simpan PIN'),
          ),
        ],
      ),
    ),
  );

  if (changed == true && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: AppColors.primary800,
        content: const Text('Password / PIN berhasil diperbarui.'),
      ),
    );
  }
}
