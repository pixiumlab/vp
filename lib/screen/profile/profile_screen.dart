import 'dart:async';
import 'dart:developer';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:iyfvpn/utils/app_toast.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:iyfvpn/screen/auth/signin_screen.dart';
import 'package:iyfvpn/utils/app_colors.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../controller/app_setting_controller.dart';
import '../../controller/auth_controller.dart';
import '../../controller/general_setting_controller.dart';
import '../../controller/profile_controller.dart';
import '../../utils/app_platform.dart';
import '../../utils/desktop_navigation.dart';
import '../../utils/premium_access.dart';
import '../home/open_vpn_home_screen.dart';
import '../home/v2_home_screen.dart';
import '../home/wg_home_screen.dart';
import '../in_app_purchase/in_app_purchase_screen.dart';
import '../../widget/responsive_layout.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  void checkAuthAndFetchProfile() async {
    String token = await Get.find<AuthController>().getAuthToken();
    if (token.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        Get.find<ProfileController>().cancelIfTrialExpired(
          refreshProfile: true,
          notifyUser: false,
        ).then((_) {
          log("profile data>>>${Get.find<ProfileController>().profileData}");
        });
      });
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      checkAuthAndFetchProfile();
    });
  }

  bool _isOn(dynamic value) {
    return value == 1 || value == '1' || value == true;
  }

  DateTime? _parseExpiry(String? value) {
    if (value == null || value.isEmpty) return null;
    return DateTime.tryParse(value);
  }

  DateTime? _shortVipLeft(String? value) {
    final expiry = _parseExpiry(value);
    if (expiry == null) return null;
    final left = expiry.difference(DateTime.now());
    if (left.isNegative || left.inHours >= 24) return null;
    return expiry;
  }

  String _expiryLabel(String value) {
    final expiry = _parseExpiry(value);
    if (expiry == null) return formatDate(value);
    if (expiry.difference(DateTime.now()).inHours < 24) {
      return DateFormat('dd MMM, yyyy HH:mm').format(expiry.toLocal());
    }
    return formatDate(value);
  }

  String formatDate(String dateString) {
    try {
      DateTime date = DateTime.parse(dateString);
      return DateFormat('dd MMM, yyyy').format(date);
    } catch (e) {
      return "-";
    }
  }

  // Calculate days remaining until subscription expires
  int calculateDaysRemaining(String? expiredDateString) {
    if (expiredDateString == null || expiredDateString.isEmpty) return 0;

    try {
      final expiredDate = DateTime.parse(expiredDateString);
      final now = DateTime.now();
      final difference = expiredDate.difference(now);

      // Return days remaining (0 if expired)
      return difference.inDays >= 0 ? difference.inDays : 0;
    } catch (e) {
      return 0;
    }
  }

  // Check if subscription is expired
  bool isSubscriptionExpired(String? expiredDateString) {
    if (expiredDateString == null || expiredDateString.isEmpty) return true;

    try {
      final expiredDate = DateTime.parse(expiredDateString);
      final now = DateTime.now();
      return expiredDate.isBefore(now);
    } catch (e) {
      return true;
    }
  }

  // Navigate to selected protocol home screen
  Future<void> _navigateToSelectedProtocol() async {
    if (AppPlatform.isDesktop) {
      await navigateToVpnHome(replaceAll: true);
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
            Get.offAll(() => const OpenVpnHomeScreen(), transition: Transition.leftToRight);
            return;
          case 'v2ray':
            Get.offAll(() => const V2HomeScreen(), transition: Transition.leftToRight);
            return;
          case 'wireguard':
            Get.offAll(() => const WGHomeScreen(), transition: Transition.leftToRight);
            return;
          default:
            Get.offAll(() => const V2HomeScreen(), transition: Transition.leftToRight);
            return;
        }
      } else {
        // If API data is not available, default to V2Ray
        Get.offAll(() => const V2HomeScreen(), transition: Transition.leftToRight);
        return;
      }
    }

    // User has selected a protocol locally, use that
    if (selectedProtocol == 'openvpn') {
      Get.offAll(() => const OpenVpnHomeScreen(), transition: Transition.leftToRight);
    } else if (selectedProtocol == 'v2ray') {
      Get.offAll(() => const V2HomeScreen(), transition: Transition.leftToRight);
    } else if (selectedProtocol == 'wireguard') {
      Get.offAll(() => const WGHomeScreen(), transition: Transition.leftToRight);
    } else {
      // Automatic (Recommended) or any other value - use default from API
      final generalSettingController = Get.find<GeneralSettingController>();
      final generalData = generalSettingController.appGeneralData;

      if (generalData != null) {
        String defaultProtocol = generalData['default_protocol'] ?? 'v2ray';

        switch (defaultProtocol.toLowerCase()) {
          case 'openvpn':
            Get.offAll(() => const OpenVpnHomeScreen(), transition: Transition.leftToRight);
            return;
          case 'v2ray':
            Get.offAll(() => const V2HomeScreen(), transition: Transition.leftToRight);
            return;
          case 'wireguard':
            Get.offAll(() => const WGHomeScreen(), transition: Transition.leftToRight);
            return;
          default:
            Get.offAll(() => const V2HomeScreen(), transition: Transition.leftToRight);
            return;
        }
      } else {
        Get.offAll(() => const V2HomeScreen(), transition: Transition.leftToRight);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return GetBuilder<ProfileController>(
      builder: (profileController) {
        return PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, result) async {
            if (didPop) return;
            await _navigateToSelectedProtocol();
          },
          child: Scaffold(
            backgroundColor: AppColors.appBgColor,
            appBar: AppBar(
              backgroundColor: AppColors.appBgColor,
              elevation: 0,
              leading: IconButton(
                icon: const Icon(Icons.arrow_back, color: Colors.white),
                onPressed: () => _navigateToSelectedProtocol(),
              ),
              title: Text(
                'Profile'.tr,
                style: GoogleFonts.poppins(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),
              centerTitle: true,
            ),
            body: SafeArea(
              child: FutureBuilder<String?>(
                future: Get.find<AuthController>().getAuthToken(),
                builder: (context, snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting) {
                    return const Center(child: CircularProgressIndicator(color: Colors.blue,
                    strokeWidth: 2,
                    ));
                  }

                  final authToken = snapshot.data;

                  // Not logged in
                  if (authToken == null || authToken.isEmpty) {
                    return _buildNotLoggedInUI();
                  }

                  if (profileController.isLoading || profileController.profileData == null) {
                    return const Center(child: CircularProgressIndicator(color: Colors.blue,
                    strokeWidth: 2,
                    ));
                  }

                  final data = profileController.profileData!;
                  final isPremium = profileController.isPremiumActive(data);

                  return ResponsiveBody(
                    maxWidth: 520,
                    centerInViewport: true,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _buildProfileCard(context, data),
                        const SizedBox(height: 20),
                        _buildAccountCard(data, isPremium),
                        if (!isPremium) ...[
                          const SizedBox(height: 24),
                          _buildBuyButton(),
                        ],
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
        );
      },
    );
  }

  // -------------------------------
  // COMPONENTS
  // -------------------------------

  Widget _buildProfileCard(BuildContext context, Map<String, dynamic> data) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: _cardDecoration(),
      child: Row(
        children: [
          CircleAvatar(
            radius: 40,
            backgroundColor: Colors.blue.withValues(alpha: 0.12),
            child: Icon(Icons.person_rounded, color: Colors.blue, size: 45),
          ),
          const SizedBox(width: 18),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  data["name"] ?? "Unknown".tr,
                  style: GoogleFonts.poppins(
                    fontSize: 20,
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  data["email"] ?? "No email".tr,
                  style: GoogleFonts.poppins(
                    fontSize: 15,
                    color: Colors.white70,
                  ),
                ),
                const SizedBox(height: 8),
                _buildCompactLogoutButton(context),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAccountCard(Map<String, dynamic> data, bool isPremium) {
    final expiredDateString = data["expired_date"]?.toString() ?? "";
    final daysRemaining = calculateDaysRemaining(expiredDateString);
    final isExpired = isSubscriptionExpired(expiredDateString);

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: _cardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                isPremium ? Icons.workspace_premium_rounded : Icons.account_circle_outlined,
                color: isPremium ? Colors.blue[700] : AppColors.appPrimaryColor,
                size: 26,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  isPremium ? "Premium Account".tr : "Free Account".tr,
                  style: GoogleFonts.poppins(
                    fontSize: 18,
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          _buildInfoRow(Icons.calendar_today_outlined, "Joined".tr, formatDate(data["created_at"] ?? "")),

          if (isPremium) ...[
            const SizedBox(height: 14),

            // Expiry Date
            _buildInfoRow(
              Icons.event_rounded,
              "Expires On".tr,
              _expiryLabel(expiredDateString),
            ),

            const SizedBox(height: 16),

            if (_shortVipLeft(expiredDateString) != null)
              _HourCountdown(
                expiresAt: _shortVipLeft(expiredDateString)!,
                label: data['pakage_name']?.toString() == 'Free VIP' ? 'Free VIP'.tr : 'Time left'.tr,
              )
            else if (!isExpired && daysRemaining > 0)
              _buildCountdownBadge(daysRemaining)
            else
              _buildExpiredBadge(),

            const SizedBox(height: 16),
            if (_isOn(data['play_active']))
              _buildCancelSubscriptionButton()
            else if (_isOn(data['manual_active']))
              Text(
                'Premium granted by admin'.tr,
                style: GoogleFonts.inter(
                  fontSize: 13,
                  color: Colors.blue[800],
                  fontWeight: FontWeight.w600,
                ),
              ),
          ],
        ],
      ),
    );
  }

  // Professional countdown badge
  Widget _buildCountdownBadge(int daysRemaining) {
    Color badgeColor;
    Color bgColor;
    IconData icon;
    String message;

    if (daysRemaining <= 3) {
      // Critical - 3 days or less
      badgeColor = const Color(0xFFEF4444);
      bgColor = const Color(0xFFFEE2E2);
      icon = Icons.warning_rounded;
      message = "Expiring Soon".tr;
    } else if (daysRemaining <= 7) {
      // Warning - 7 days or less
      badgeColor = const Color(0xFFF59E0B);
      bgColor = const Color(0xFFFEF3C7);
      icon = Icons.schedule_rounded;
      message = "Expiring Soon".tr;
    } else {
      // Active - more than 7 days
      badgeColor = const Color(0xFF10B981);
      bgColor = const Color(0xFFD1FAE5);
      icon = Icons.check_circle_rounded;
      message = "Active".tr;
    }

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: badgeColor.withValues(alpha: 0.3), width: 1),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: badgeColor.withValues(alpha: 0.15),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: badgeColor, size: 20),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  message,
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    color: badgeColor,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Text(
                      '$daysRemaining',
                      style: GoogleFonts.inter(
                        fontSize: 24,
                        color: badgeColor,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      daysRemaining == 1 ? 'day left'.tr : 'days left'.tr,
                      style: GoogleFonts.inter(
                        fontSize: 14,
                        color: badgeColor.withValues(alpha: 0.8),
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // Expired badge
  Widget _buildExpiredBadge() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFFFEE2E2),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFEF4444).withValues(alpha: 0.3), width: 1),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: const Color(0xFFEF4444).withValues(alpha: 0.15),
              shape: BoxShape.circle,
            ),
            child: const Icon(Icons.error_rounded, color: Color(0xFFEF4444), size: 20),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Subscription Expired'.tr,
                  style: GoogleFonts.inter(
                    fontSize: 14,
                    color: const Color(0xFFEF4444),
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Renew to continue premium features'.tr,
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    color: const Color(0xFFEF4444).withValues(alpha: 0.8),
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCancelSubscriptionButton() {
    return GetBuilder<ProfileController>(
      builder: (controller) {
        return SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            onPressed: controller.isLoadingCancel
                ? null
                : () => _showCancelSubscriptionDialog(context),
            style: OutlinedButton.styleFrom(
              foregroundColor: const Color(0xFFEF4444),
              side: const BorderSide(color: Color(0xFFEF4444)),
              padding: const EdgeInsets.symmetric(vertical: 12),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            icon: controller.isLoadingCancel
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFFEF4444)),
                  )
                : const Icon(Icons.cancel_outlined, size: 18),
            label: Text(
              controller.isLoadingCancel ? 'Cancelling...'.tr : 'Cancel subscription'.tr,
              style: GoogleFonts.poppins(fontSize: 14, fontWeight: FontWeight.w600),
            ),
          ),
        );
      },
    );
  }

  void _showCancelSubscriptionDialog(BuildContext context) {
    showDialog(
      context: context,
      builder: (_) => Dialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        backgroundColor: AppColors.appBgColor,
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.cancel_outlined, color: Color(0xFFEF4444), size: 50),
              const SizedBox(height: 16),
              Text(
                'Cancel subscription?'.tr,
                style: GoogleFonts.poppins(fontSize: 20, fontWeight: FontWeight.bold, color: Colors.white),
              ),
              const SizedBox(height: 10),
              Text(
                'You will lose premium access immediately. Cancel billing in the store too so you are not charged again.'.tr,
                textAlign: TextAlign.center,
                style: GoogleFonts.poppins(fontSize: 15, color: Colors.white70, height: 1.4),
              ),
              const SizedBox(height: 24),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.pop(context),
                      style: OutlinedButton.styleFrom(
                        side: const BorderSide(color: Colors.blue),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                      child: Text(
                        'Keep'.tr,
                        style: GoogleFonts.poppins(fontSize: 15, fontWeight: FontWeight.w600, color: Colors.blue),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ElevatedButton(
                      onPressed: () async {
                        Navigator.pop(context);
                        await _cancelSubscriptionNow();
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFFEF4444),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                      child: Text(
                        'Cancel plan'.tr,
                        style: GoogleFonts.poppins(fontSize: 15, fontWeight: FontWeight.w600, color: Colors.white),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _cancelSubscriptionNow() async {
    final controller = Get.find<ProfileController>();
    final status = await controller.cancelSubscriptionData(markCancelled: true);
    if (status == 200) {
      final stillPremium = controller.isPremiumActive(controller.profileData);
      AppToast.showToast(
        msg: stillPremium
            ? 'Google Play plan canceled. Admin premium is still active.'.tr
            : 'Premium access removed'.tr,
        backgroundColor: Colors.orange,
        textColor: Colors.white,
      );
      await _openStoreSubscriptions();
    } else {
      AppToast.showToast(
        msg: 'Could not cancel subscription. Try again.'.tr,
        backgroundColor: Colors.red,
        textColor: Colors.white,
      );
    }
  }

  Future<void> _openStoreSubscriptions() async {
    final uri = Uri.parse(
      Platform.isIOS
          ? 'https://apps.apple.com/account/subscriptions'
          : 'https://play.google.com/store/account/subscriptions',
    );
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (e) {
      log('Could not open store subscriptions: $e');
    }
  }

  Widget _buildBuyButton() {
    return SizedBox(
      width: double.infinity,
      child: ElevatedButton.icon(
        style: ElevatedButton.styleFrom(
          backgroundColor: AppColors.appPrimaryColor,
          foregroundColor: AppColors.appOnPrimaryColor,
          elevation: 0,
          padding: const EdgeInsets.symmetric(vertical: 15),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
        icon: const Icon(Icons.shopping_bag_outlined, size: 20),
        label: Text(
          "Buy Now".tr,
          style: GoogleFonts.poppins(fontSize: 15, fontWeight: FontWeight.bold),
        ),
        onPressed: () => Get.to(
          () => const InAppPurchaseScreen(),
          transition: Transition.rightToLeftWithFade,
        ),
      ),
    );
  }

  Widget _buildCompactLogoutButton(BuildContext context) {
    return Material(
      color: const Color(0xFFEF4444).withValues(alpha: 0.15),
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        onTap: () => _showLogoutDialog(context),
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.logout_rounded, size: 14, color: Color(0xFFEF4444)),
              const SizedBox(width: 4),
              Text(
                'Logout'.tr,
                style: GoogleFonts.poppins(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFFEF4444),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildInfoRow(IconData icon, String label, String value) {
    return Row(
      children: [
        Icon(icon, color: AppColors.appPrimaryColor, size: 20),
        const SizedBox(width: 10),
        Text(
          "$label: ",
          style: GoogleFonts.poppins(
            fontSize: 15,
            color: Colors.white,
            fontWeight: FontWeight.w500,
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: GoogleFonts.poppins(
              fontSize: 15,
              color: Colors.white,
              fontWeight: FontWeight.w600,
            ),
            textAlign: TextAlign.right,
          ),
        ),
      ],
    );
  }

  Widget _buildNotLoggedInUI() {
    return ResponsiveBody(
      maxWidth: 520,
      centerInViewport: true,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Icon(Icons.lock_outline_rounded, size: 70, color: AppColors.appPrimaryColor),
          const SizedBox(height: 24),
          Text(
            "You're not logged in!".tr,
            style: GoogleFonts.poppins(
              fontSize: 22,
              color: Colors.white,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            "Please login to view your profile and account details.".tr,
            textAlign: TextAlign.center,
            style: GoogleFonts.poppins(fontSize: 15, color: Colors.white70, height: 1.4),
          ),
          const SizedBox(height: 24),
          ElevatedButton(
            onPressed: () => Get.to(() => const SignInScreen(), transition: Transition.rightToLeft),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.appPrimaryColor,
              foregroundColor: AppColors.appOnPrimaryColor,
              padding: const EdgeInsets.symmetric(horizontal: 40, vertical: 14),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            child: Text("Login Now".tr, style: GoogleFonts.poppins(fontSize: 16, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  void _showLogoutDialog(BuildContext context) {
    showDialog(
      context: context,
      barrierDismissible: true,
      builder: (dialogContext) => Dialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 48),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        backgroundColor: AppColors.appBgColor,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 300),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 18, 18, 14),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.logout_rounded, color: AppColors.appPrimaryColor, size: 32),
                const SizedBox(height: 10),
                Text(
                  'Logout?'.tr,
                  style: GoogleFonts.poppins(fontSize: 17, fontWeight: FontWeight.bold, color: Colors.white),
                ),
                const SizedBox(height: 6),
                Text(
                  'Are you sure you want to logout?'.tr,
                  textAlign: TextAlign.center,
                  style: GoogleFonts.poppins(fontSize: 13, color: Colors.white70, height: 1.35),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => Navigator.pop(dialogContext),
                        style: OutlinedButton.styleFrom(
                          side: BorderSide(color: Colors.white.withValues(alpha: 0.35)),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                          padding: const EdgeInsets.symmetric(vertical: 10),
                        ),
                        child: Text(
                          'Cancel'.tr,
                          style: GoogleFonts.poppins(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: ElevatedButton(
                        onPressed: () async {
                          Navigator.pop(dialogContext);
                          await PremiumAccess.revoke(markCancelled: false);
                          if (Get.isRegistered<AppSettingController>()) {
                            Get.find<AppSettingController>().applyLocalPremium(false);
                          }
                          await Get.find<AuthController>().removeUserToken();
                          Get.offAll(() => const SignInScreen(), transition: Transition.leftToRight);
                          AppToast.showToast(
                            msg: "Logout Success".tr,
                            backgroundColor: Colors.green,
                            textColor: Colors.white,
                          );
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFFEF4444),
                          foregroundColor: Colors.white,
                          elevation: 0,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                          padding: const EdgeInsets.symmetric(vertical: 10),
                        ),
                        child: Text(
                          'Logout'.tr,
                          style: GoogleFonts.poppins(fontSize: 13, fontWeight: FontWeight.w600),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  BoxDecoration _cardDecoration() {
    return BoxDecoration(
      color: AppColors.appBgColor,
      borderRadius: BorderRadius.circular(20),
      border: Border.all(
        color: Colors.white.withValues(alpha: 0.12),
        width: 1,
      ),
      boxShadow: [
        BoxShadow(
          color: Colors.black.withValues(alpha: 0.04),
          blurRadius: 8,
          offset: const Offset(0, 4),
        ),
      ],
    );
  }
}

class _HourCountdown extends StatefulWidget {
  final DateTime expiresAt;
  final String label;

  const _HourCountdown({required this.expiresAt, required this.label});

  @override
  State<_HourCountdown> createState() => _HourCountdownState();
}

class _HourCountdownState extends State<_HourCountdown> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  String _clock(Duration left) {
    final total = left.isNegative ? 0 : left.inSeconds;
    final hours = total ~/ 3600;
    final minutes = (total % 3600) ~/ 60;
    final seconds = total % 60;
    String two(int value) => value.toString().padLeft(2, '0');
    return '${two(hours)}:${two(minutes)}:${two(seconds)}';
  }

  @override
  Widget build(BuildContext context) {
    final left = widget.expiresAt.difference(DateTime.now());
    final urgent = !left.isNegative && left.inHours < 1;
    final color = urgent ? const Color(0xFFFFB84D) : AppColors.appPrimaryColor;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            widget.label,
            style: GoogleFonts.inter(
              fontSize: 13,
              color: color,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            _clock(left),
            style: GoogleFonts.inter(
              fontSize: 28,
              color: Colors.white,
              fontWeight: FontWeight.w700,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}
