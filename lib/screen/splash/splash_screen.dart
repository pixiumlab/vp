import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:iyfvpn/di_container.dart' as di;
import 'package:iyfvpn/screen/home/v2_home_screen.dart';
import 'package:iyfvpn/utils/app_colors.dart';
import 'package:iyfvpn/utils/app_platform.dart';
import 'package:iyfvpn/utils/desktop_navigation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:package_info_plus/package_info_plus.dart';
// Import controllers to use typed Get.find
import 'package:iyfvpn/controller/app_update_controller.dart';
import 'package:iyfvpn/controller/general_setting_controller.dart';
import 'package:iyfvpn/controller/app_setting_controller.dart';
import 'package:iyfvpn/controller/profile_controller.dart';
import 'package:iyfvpn/data/repository/vpn_session_repo.dart';
import '../home/open_vpn_home_screen.dart';
import '../home/wg_home_screen.dart';

// Splash Screen
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  AppUpdateController? _appUpdateController;
  GeneralSettingController? _generalSettingController;
  AppSettingController? _appSettingController;

  @override
  void initState() {
    super.initState();
    _initializeApp();
  }

  Future<void> _initializeApp() async {
    final started = DateTime.now();
    await di.init();

    if (Get.isRegistered<AppUpdateController>()) {
      _appUpdateController = Get.find<AppUpdateController>();
    }
    if (Get.isRegistered<GeneralSettingController>()) {
      _generalSettingController = Get.find<GeneralSettingController>();
    }
    if (Get.isRegistered<AppSettingController>()) {
      _appSettingController = Get.find<AppSettingController>();
    }
    if (Get.isRegistered<VpnSessionRepo>()) {
      unawaited(Get.find<VpnSessionRepo>().heartbeat());
    }

    if (_generalSettingController != null) {
      unawaited(_generalSettingController!.getGeneralData());
    }
    if (_appSettingController != null) {
      unawaited(_appSettingController!.getAppSettingData());
    }
    unawaited(_checkTrialInBackground());

    try {
      if (_appUpdateController != null) {
        await _appUpdateController!.getUpdateData().timeout(const Duration(seconds: 3));
      }
    } catch (e) {
      if (kDebugMode) print('App update fetch timeout or error: $e');
    }

    final updateDialogShown = await _checkForUpdates();
    if (updateDialogShown) return;

    const minSplash = Duration(milliseconds: 1500);
    final elapsed = DateTime.now().difference(started);
    if (elapsed < minSplash) {
      await Future.delayed(minSplash - elapsed);
    }

    if (!mounted) return;
    await _navigateToSelectedProtocol();
  }

  Future<void> _checkTrialInBackground() async {
    try {
      if (!Get.isRegistered<ProfileController>()) return;
      final prefs = await SharedPreferences.getInstance();
      final authToken = prefs.getString('auth_token');
      if (authToken == null || authToken.isEmpty) return;
      await Get.find<ProfileController>().cancelIfTrialExpired(
        refreshProfile: true,
        notifyUser: true,
      );
    } catch (e) {
      if (kDebugMode) print('Trial check failed: $e');
    }
  }

  Future<bool> _checkForUpdates() async {
    try {
      final updateData = _asStringMap(_appUpdateController?.appUpdateData);
      if (updateData == null) return false;

      final packageInfo = await PackageInfo.fromPlatform();
      final currentVersion = packageInfo.version;
      final currentBuild = packageInfo.buildNumber;
      if (kDebugMode) {
        print('Current app version: $currentVersion+$currentBuild');
      }

      final remoteVersion = _asText(updateData['app_version']);
      if (remoteVersion.isEmpty) return false;

      final popupTitle = _asText(
        updateData['popup_title'],
        fallback: 'New Update Available!',
      );
      final popupContent = _asText(
        updateData['popup_content'],
        fallback: 'Please update the app to get new features!',
      );
      final appUrl = _asText(updateData['app_url']);

      if (!_isUpdateRequired(
        currentVersion: currentVersion,
        currentBuild: currentBuild,
        remoteVersion: remoteVersion,
      )) {
        return false;
      }

      if (!mounted) return false;

      final isForced = _asFlag(updateData['force_update']);
      await _showUpdateDialog(
        title: popupTitle,
        content: popupContent,
        appUrl: appUrl,
        isForceUpdate: isForced,
      );
      return isForced;
    } catch (e) {
      if (kDebugMode) {
        print('Error checking for updates: $e');
      }
      return false;
    }
  }

  Map<String, dynamic>? _asStringMap(dynamic raw) {
    if (raw is Map<String, dynamic>) return raw;
    if (raw is Map) return Map<String, dynamic>.from(raw);
    return null;
  }

  String _asText(dynamic value, {String fallback = ''}) {
    if (value == null) return fallback;
    final text = value.toString().trim();
    return text.isEmpty ? fallback : text;
  }

  bool _asFlag(dynamic value) {
    if (value == true || value == 1) return true;
    final text = value.toString().trim().toLowerCase();
    return text == '1' || text == 'true' || text == 'yes';
  }

  bool _isUpdateRequired({
    required String currentVersion,
    required String currentBuild,
    required String remoteVersion,
  }) {
    final current = _parseAppVersion(currentVersion, fallbackBuild: currentBuild);
    final remote = _parseAppVersion(remoteVersion);
    for (int i = 0; i < 3; i++) {
      if (remote[i] > current[i]) return true;
      if (remote[i] < current[i]) return false;
    }
    return remote[3] > current[3];
  }

  List<int> _parseAppVersion(String raw, {String fallbackBuild = '0'}) {
    var value = raw.trim().toLowerCase();
    if (value.startsWith('v')) {
      value = value.substring(1);
    }

    var build = int.tryParse(fallbackBuild.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;
    if (value.contains('+')) {
      final pieces = value.split('+');
      value = pieces.first;
      build = int.tryParse(pieces.last.replaceAll(RegExp(r'[^0-9]'), '')) ?? build;
    }
    value = value.split('-').first;

    final parts = value
        .split('.')
        .map((part) => int.tryParse(part.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0)
        .toList();
    while (parts.length < 3) {
      parts.add(0);
    }

    return [parts[0], parts[1], parts[2], build];
  }

  Future<void> _showUpdateDialog({
    required String title,
    required String content,
    required String appUrl,
    required bool isForceUpdate,
  }) async {
    // Use Get.dialog (GetX) to show the same dialog content. Returns when dialog is closed.
    await Get.dialog(
      PopScope(
        canPop: !isForceUpdate,
        child: Dialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
          backgroundColor: AppColors.appBgColor,
          elevation: 0,
          child: Container(
            padding: const EdgeInsets.all(32),
            decoration: BoxDecoration(
              color: AppColors.appBgColor,
              borderRadius: BorderRadius.circular(24),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.1),
                  blurRadius: 40,
                  offset: const Offset(0, 10),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Icon Container with gradient background
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        AppColors.appPrimaryColor.withValues(alpha: 0.1),
                        AppColors.appPrimaryColor.withValues(alpha: 0.05),
                      ],
                    ),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.system_update_rounded,
                    size: 56,
                    color: AppColors.appPrimaryColor,
                  ),
                ),
                const SizedBox(height: 24),
                // Title
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF1A1A2E),
                    letterSpacing: 0.3,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 12),
                // Content
                Text(
                  content,
                  style: TextStyle(
                    fontSize: 15,
                    color: Colors.grey[600],
                    height: 1.5,
                    letterSpacing: 0.2,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 28),
                // Update Button
                SizedBox(
                  width: double.infinity,
                  height: 52,
                  child: ElevatedButton(
                    onPressed: () async {
                      if (appUrl.isNotEmpty) {
                        final uri = Uri.parse(appUrl);
                        if (await canLaunchUrl(uri)) {
                          await launchUrl(uri, mode: LaunchMode.externalApplication);
                        }
                      }
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.appPrimaryColor,
                      foregroundColor: AppColors.appOnPrimaryColor,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                      shadowColor: AppColors.appPrimaryColor.withValues(alpha: 0.3),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.download_rounded, size: 20),
                        SizedBox(width: 8),
                        Text(
                          'Update Now'.tr,
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 0.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                // Maybe Later Button (only for non-force updates)
                if (!isForceUpdate) ...[
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: TextButton(
                      onPressed: () {
                        Get.back();
                      },
                      style: TextButton.styleFrom(
                        foregroundColor: Colors.grey[600],
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      child: Text(
                        'Maybe Later'.tr,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w500,
                          letterSpacing: 0.3,
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
      barrierDismissible: !isForceUpdate,
    );

    // If user selected Maybe Later (non-forced), continue navigation from caller
  }
  Future<void> _navigateToSelectedProtocol() async {
    if (AppPlatform.isDesktop) {
      await navigateToVpnHome();
      return;
    }
    SharedPreferences prefs = await SharedPreferences.getInstance();
    String? selectedProtocol = prefs.getString('selected_vpn_protocol');

    // If user hasn't selected a protocol, use default from API
    if (selectedProtocol == null || selectedProtocol.isEmpty) {
      final generalSettingController = Get.find<GeneralSettingController>();
      final generalData = generalSettingController.appGeneralData;

      if (generalData != null) {
        String defaultProtocol = generalData['default_protocol'] ?? 'v2ray';

        // Navigate based on default protocol from API
        switch (defaultProtocol.toLowerCase()) {
          case 'openvpn':
            Get.off(() => const OpenVpnHomeScreen(), transition: Transition.fade, duration: const Duration(milliseconds: 220));
            return;
          case 'v2ray':
            Get.off(() => const V2HomeScreen(), transition: Transition.fade, duration: const Duration(milliseconds: 220));
            return;
          case 'wireguard':
            Get.off(() => const WGHomeScreen(), transition: Transition.fade, duration: const Duration(milliseconds: 220));
            return;
          default:
            Get.off(() => const V2HomeScreen(), transition: Transition.fade, duration: const Duration(milliseconds: 220));
            return;
        }
      } else {
        // If API data is not available, default to V2Ray
        Get.off(() => const V2HomeScreen(), transition: Transition.fade, duration: const Duration(milliseconds: 220));
        return;
      }
    }

    // User has selected a protocol locally, use that
    if (selectedProtocol == 'openvpn') {
      Get.off(() => const OpenVpnHomeScreen(), transition: Transition.fade, duration: const Duration(milliseconds: 220));
    } else if (selectedProtocol == 'v2ray') {
      Get.off(() => const V2HomeScreen(), transition: Transition.fade, duration: const Duration(milliseconds: 220));
    } else if (selectedProtocol == 'wireguard') {
      Get.off(() => const WGHomeScreen(), transition: Transition.fade, duration: const Duration(milliseconds: 220));
    } else {
      // Automatic (Recommended) or any other value - use default from API
      final generalSettingController = Get.find<GeneralSettingController>();
      final generalData = generalSettingController.appGeneralData;

      if (generalData != null) {
        String defaultProtocol = generalData['default_protocol'] ?? 'v2ray';

        switch (defaultProtocol.toLowerCase()) {
          case 'openvpn':
            Get.off(() => const OpenVpnHomeScreen(), transition: Transition.fade, duration: const Duration(milliseconds: 220));
            return;
          case 'v2ray':
            Get.off(() => const V2HomeScreen(), transition: Transition.fade, duration: const Duration(milliseconds: 220));
            return;
          case 'wireguard':
            Get.off(() => const WGHomeScreen(), transition: Transition.fade, duration: const Duration(milliseconds: 220));
            return;
          default:
            Get.off(() => const V2HomeScreen(), transition: Transition.fade, duration: const Duration(milliseconds: 220));
            return;
        }
      } else {
        Get.off(() => const V2HomeScreen(), transition: Transition.fade, duration: const Duration(milliseconds: 220));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      backgroundColor: AppColors.appBgColor,
      body: _SplashPoster(),
    );
  }
}

class _SplashPoster extends StatelessWidget {
  const _SplashPoster();

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final logo = (constraints.maxHeight * 0.30).clamp(168.0, 250.0);
        final verticalInset = (constraints.maxHeight * 0.065).clamp(32.0, 64.0);
        return Stack(
          fit: StackFit.expand,
          children: [
            const CustomPaint(painter: _SplashBackdropPainter()),
            SafeArea(
              child: Padding(
                padding: EdgeInsets.fromLTRB(26, verticalInset, 26, verticalInset),
                child: Column(
                  children: [
                    const _SplashBrand(),
                    const SizedBox(height: 22),
                    Text(
                      'FREE WITH SIGN-UP'.tr,
                      textAlign: TextAlign.center,
                      style: GoogleFonts.inter(
                        color: Colors.white,
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.2,
                        height: 1.25,
                      ),
                    ),
                    const SizedBox(height: 4),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: '48',
                              style: GoogleFonts.inter(
                                color: AppColors.appPrimaryColor,
                                fontSize: 44,
                                fontWeight: FontWeight.w800,
                                height: 1.05,
                              ),
                            ),
                            TextSpan(
                              text: '-HOUR TRIAL'.tr,
                              style: GoogleFonts.inter(
                                color: Colors.white,
                                fontSize: 28,
                                fontWeight: FontWeight.w700,
                                height: 1.05,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    Expanded(
                      child: Center(
                        child: _SplashLogo(size: logo),
                      ),
                    ),
                    const _SplashFeature(
                      icon: Icons.layers_rounded,
                      title: 'Multiple Protocols',
                      detail: 'V2Ray · OpenVPN · WireGuard',
                    ),
                    const _SplashFeature(
                      icon: Icons.web_asset_rounded,
                      title: 'Built-in Incognito Browser',
                      detail: 'Browse with more privacy',
                    ),
                    const _SplashFeature(
                      icon: Icons.bookmark_border_rounded,
                      title: 'Bookmarks',
                      detail: 'Quickly access your saved websites',
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _SplashBrand extends StatelessWidget {
  const _SplashBrand();

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(
          'IYFVPN',
          textAlign: TextAlign.center,
          style: GoogleFonts.inter(
            color: Colors.white,
            fontSize: 34,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.4,
            height: 1.1,
          ),
        ),
        const SizedBox(height: 4),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(width: 28, height: 1, color: Colors.white38),
            const SizedBox(width: 10),
            Text(
              'VPN ACCELERATOR'.tr,
              style: GoogleFonts.inter(
                color: Colors.white,
                fontSize: 14,
                fontWeight: FontWeight.w600,
                letterSpacing: 1.1,
                height: 1.2,
              ),
            ),
            const SizedBox(width: 10),
            Container(width: 28, height: 1, color: Colors.white38),
          ],
        ),
      ],
    );
  }
}

class _SplashLogo extends StatelessWidget {
  final double size;

  const _SplashLogo({required this.size});

  @override
  Widget build(BuildContext context) {
    return Image.asset(
      'assets/images/iyf-app-logo-mark.png',
      width: size * 0.78,
      height: size,
      fit: BoxFit.contain,
      filterQuality: FilterQuality.high,
    );
  }
}

class _SplashFeature extends StatelessWidget {
  final IconData icon;
  final String title;
  final String detail;

  const _SplashFeature({
    required this.icon,
    required this.title,
    required this.detail,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Icon(icon, color: const Color(0xFF7DF6FF), size: 30),
          Container(
            width: 1,
            height: 36,
            margin: const EdgeInsets.symmetric(horizontal: 14),
            color: Colors.white24,
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title.tr,
                  style: GoogleFonts.inter(
                    color: Colors.white,
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    height: 1.25,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  detail.tr,
                  style: GoogleFonts.inter(
                    color: const Color(0xF2FFFFFF),
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    height: 1.3,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SplashBackdropPainter extends CustomPainter {
  const _SplashBackdropPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color(0xFF04182E),
            Color(0xFF06345C),
            Color(0xFF021428),
            Color(0xFF010A16),
          ],
          stops: [0, 0.38, 0.72, 1],
        ).createShader(rect),
    );

    void glow(Offset center, double radius, List<Color> colors) {
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..shader = RadialGradient(colors: colors).createShader(
            Rect.fromCircle(center: center, radius: radius),
          ),
      );
    }

    glow(
      Offset(size.width * 0.82, size.height * 0.08),
      size.width * 0.55,
      const [Color(0x5538CFFF), Color(0x0038CFFF)],
    );
    glow(
      Offset(size.width * 0.5, size.height * 0.46),
      size.width * 0.9,
      const [Color(0x331AD8FF), Color(0x0014B4FF)],
    );
    glow(
      Offset(size.width * 0.12, size.height * 0.78),
      size.width * 0.48,
      const [Color(0x3328E0C8), Color(0x0028E0C8)],
    );

    final streak = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 14
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10)
      ..shader = const LinearGradient(
        colors: [Color(0x0000F0FF), Color(0xEE8AF7FF), Color(0x0000F0FF)],
      ).createShader(rect);

    final upper = Path()
      ..moveTo(-30, size.height * 0.40)
      ..quadraticBezierTo(size.width * 0.28, size.height * 0.30, size.width * 0.55, size.height * 0.46)
      ..quadraticBezierTo(size.width * 0.82, size.height * 0.60, size.width + 40, size.height * 0.42);
    canvas.drawPath(upper, streak);

    final lower = Path()
      ..moveTo(-20, size.height * 0.62)
      ..quadraticBezierTo(size.width * 0.45, size.height * 0.74, size.width + 24, size.height * 0.52);
    canvas.drawPath(lower, streak..strokeWidth = 8);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

