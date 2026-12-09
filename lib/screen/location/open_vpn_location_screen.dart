import '../../utils/app_colors.dart';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:iyfvpn/screen/home/open_vpn_home_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:iyfvpn/utils/app_toast.dart';
import '../../controller/open_vpn_controller.dart';
import '../../controller/auth_controller.dart';
import '../../controller/profile_controller.dart';
import '../../utils/server_load.dart';
import '../../utils/vpn_config_codec.dart';
import '../auth/signin_screen.dart';
import '../in_app_purchase/in_app_purchase_screen.dart';

class OpenVpnLocationScreen extends StatefulWidget {
  const OpenVpnLocationScreen({super.key});

  @override
  State<OpenVpnLocationScreen> createState() => _OpenVpnLocationScreenState();
}

class _OpenVpnLocationScreenState extends State<OpenVpnLocationScreen> {

  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';

  Future<void> saveOpenVpnServerData(
      dynamic serverId,
      String serverName,
      String username,
      String password,
      String config,
      String isPremium,
      String countryCode,
      ) async {
    SharedPreferences prefs = await SharedPreferences.getInstance();

    // Encode each string to Base64
    String encodeBase64(String input) => base64Encode(utf8.encode(input));

    final id = serverId is int ? serverId : int.tryParse('$serverId') ?? 0;
    await prefs.setInt('id', id);
    await prefs.setString('name_O', encodeBase64(serverName));
    await prefs.setString('username_O', protectStored(username));
    await prefs.setString('password_O', protectStored(password));
    await prefs.setString('link_O', protectStored(config));
    await prefs.setString('isPremium_O', encodeBase64(isPremium));
    await prefs.setString('country_code_O', encodeBase64(countryCode));
    notifyServerSelected(serverId: id, protocol: 'openvpn');
  }

  void checkAuthAndFetchProfile() async {
    final token = await Get.find<AuthController>().getAuthToken();
    if (token.isEmpty) return;

    final profileController = Get.find<ProfileController>();
    await profileController.getProfileData();
    await profileController.cancelIfTrialExpired(
      refreshProfile: false,
      notifyUser: false,
    );
  }

  @override
  void initState() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      Get.find<OpenVpnController>().getOpenVpnData();
    });
    checkAuthAndFetchProfile();
    super.initState();
  }


  @override
  Widget build(BuildContext context) {
    return GetBuilder<OpenVpnController>(builder: (openVpnController) {
      return Scaffold(
        backgroundColor: AppColors.appBgColor,
        appBar: AppBar(
          centerTitle: true,
          backgroundColor: AppColors.appBgColor,
          elevation: 0,
          automaticallyImplyLeading: false,
          leading: IconButton(
            onPressed: () => Get.back(),
            icon: const Icon(Icons.arrow_back, color: Colors.white, size: 24),
          ),
          title: Text(
            'VPN Locations'.tr,
            style: GoogleFonts.poppins(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w600),
          ),
        ),
        body: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(colors: [AppColors.appBgColor, AppColors.appBgColor, AppColors.appBgColor], begin: Alignment.topLeft, end: Alignment.bottomRight),
          ),
          child: SafeArea(
            child: Column(
              children: [
                // Search Field
                Padding(
                  padding: const EdgeInsets.all(16.0),
                  child: TextField(
                    controller: _searchController,
                    onChanged: (value) => setState(() => _searchQuery = value.toLowerCase()),
                    style: GoogleFonts.poppins(color: Colors.white),
                    decoration: InputDecoration(
                      hintText: 'Search locations...'.tr,
                      hintStyle: GoogleFonts.roboto(fontSize: 16, color: Colors.white70),
                      prefixIcon: const Icon(Icons.search, color: Colors.white),
                      suffixIcon: _searchQuery.isNotEmpty
                          ? IconButton(icon: const Icon(Icons.clear, color: Colors.white), onPressed: () => setState(() { _searchController.clear(); _searchQuery = ''; }))
                          : null,
                      filled: true,
                      fillColor: Colors.white.withValues(alpha: 0.08),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    ),
                  ),
                ),

                Expanded(
                  child: GetBuilder<OpenVpnController>(builder: (ctrl) {
                    final isLoading = ctrl.isLoadingOpenVpn;
                    final vpnServers = ctrl.vpnServers;

                    if (isLoading) {
                      return Center(child: CircularProgressIndicator(color: Colors.green, strokeWidth: 2));
                    }

                    return FutureBuilder<String>(
                      future: Future.value(Get.find<AuthController>().getAuthToken()),
                      builder: (context, snapshot) {
                        final token = snapshot.data ?? '';
                        final isLoggedIn = token.isNotEmpty;

                        final sorted = List.from(vpnServers);
                        sortServersByLoad(sorted);

                        // Filter by search
                        final filtered = _searchQuery.isEmpty
                            ? sorted
                            : sorted.where((s) => s.name.toLowerCase().contains(_searchQuery) || s.cityName.toLowerCase().contains(_searchQuery) || s.countryCode.toLowerCase().contains(_searchQuery)).toList();

                        if (filtered.isEmpty) {
                          return Center(child: Text(_searchQuery.isEmpty ? 'No servers found'.tr : 'No matching servers found'.tr, style: GoogleFonts.poppins(color: Colors.white)));
                        }

                        return GetBuilder<ProfileController>(builder: (profileController) {
                          final profileData = profileController.profileData;
                          final isPremiumUser = profileController.isPremiumActive(profileData);
                          return ListView.builder(
                            itemCount: filtered.length,
                            shrinkWrap: true,
                            physics: const BouncingScrollPhysics(),
                            itemBuilder: (context, index) {
                              final item = filtered[index];
                              final countryCode = item.countryCode.toLowerCase();
                              final isLocked = item.isPremium && (!isLoggedIn || !isPremiumUser);
                              return Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                                child: GestureDetector(
                                  onTap: () async {
                                    if (item.isPremium) {
                                      if (!isLoggedIn) {
                                        Get.to(() => SignInScreen(), transition: Transition.fadeIn);
                                        return;
                                      }
                                      if (isPremiumUser) {
                                        // Premium user - allow connection
                                        await saveOpenVpnServerData(item.id, item.name, item.username ?? '', item.password ?? '', item.config ?? '', item.isPremium.toString(), countryCode);
                                        AppToast.showToast(msg: 'Server saved'.tr, backgroundColor: Colors.green, textColor: Colors.white);
                                        Get.offAll(() => OpenVpnHomeScreen(), transition: Transition.fadeIn);
                                      } else {
                                        // No premium — expire any leftover subscription and open purchase
                                        await profileController.cancelIfTrialExpired(
                                          refreshProfile: true,
                                          notifyUser: true,
                                        );
                                        Get.to(() => InAppPurchaseScreen(), transition: Transition.rightToLeftWithFade);
                                      }
                                    } else {
                                      // Free server - allow connection
                                      await saveOpenVpnServerData(item.id, item.name, item.username ?? '', item.password ?? '', item.config ?? '', item.isPremium.toString(), countryCode);
                                      AppToast.showToast(msg: 'Server saved'.tr, backgroundColor: Colors.green, textColor: Colors.white);
                                      Get.offAll(() => OpenVpnHomeScreen(), transition: Transition.fadeIn);
                                    }
                                  },
                                  child: Container(
                                    decoration: BoxDecoration(
                                      border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    clipBehavior: Clip.antiAlias,
                                    child: Material(
                                      color: AppColors.appBgColor,
                                      child: ListTile(
                                      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                                      leading: ClipOval(
                                        child: Image.asset(
                                          'assets/flags/$countryCode.png',
                                          height: 32,
                                          width: 32,
                                          fit: BoxFit.cover,
                                          errorBuilder: (context, error, stackTrace) {
                                            return Container(
                                              height: 32,
                                              width: 32,
                                              decoration: BoxDecoration(
                                                color: const Color(0xFF2196F3).withValues(alpha: 0.1),
                                                shape: BoxShape.circle,
                                              ),
                                              child: const Icon(
                                                Icons.public_rounded,
                                                color: Color(0xFF2196F3),
                                                size: 18,
                                              ),
                                            );
                                          },
                                        ),
                                      ),
                                      title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                        Text(item.name, style: GoogleFonts.poppins(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w600)),
                                        const SizedBox(height: 4),
                                        Text(item.cityName, style: GoogleFonts.poppins(color: Colors.white70, fontSize: 14, fontWeight: FontWeight.w400)),
                                      ]),
                                      trailing: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          ServerLoadLabel(count: item.activeCount),
                                          const SizedBox(width: 8),
                                          isLocked
                                              ? Image.asset('assets/images/crown.png', height: 30, width: 30)
                                              : const Icon(Icons.chevron_right, color: Colors.grey),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              );
                            },
                          );
                        });
                      },
                    );
                  }),
                ),

              ],
            ),
          ),
        ),
      );
    });
  }

  @override
  void dispose() {
    try { _searchController.dispose(); } catch (_) {}
    super.dispose();
  }
}
