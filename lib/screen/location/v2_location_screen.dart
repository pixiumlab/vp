import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:iyfvpn/utils/app_toast.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:iyfvpn/controller/v2ray_vpn_controller.dart';
import 'package:iyfvpn/screen/auth/signin_screen.dart';
import 'package:iyfvpn/screen/home/v2_home_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:iyfvpn/utils/app_colors.dart';
import 'package:iyfvpn/utils/vpn_config_codec.dart';
import '../../controller/auth_controller.dart';
import '../../controller/profile_controller.dart';
import '../../utils/server_load.dart';
import '../in_app_purchase/in_app_purchase_screen.dart';

class V2LocationScreen extends StatefulWidget {
  const V2LocationScreen({super.key});

  @override
  State<V2LocationScreen> createState() => _V2LocationScreenState();
}

class _V2LocationScreenState extends State<V2LocationScreen> {
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';

  Future<void> saveV2rayServerData(
      dynamic serverId,
      String serverName,
      String config,
      String isPremium,
      String countryCode,
      ) async {
    SharedPreferences prefs = await SharedPreferences.getInstance();

    // Encode each string to Base64
    String encodeBase64(String input) => base64Encode(utf8.encode(input));

    final id = serverId is int ? serverId : int.tryParse('$serverId') ?? 0;
    await prefs.setInt('id', id);
    await prefs.setString('name_v', encodeBase64(serverName));
    await prefs.setString('link_v', protectStored(config));
    await prefs.setString('isPremium_v', encodeBase64(isPremium));
    await prefs.setString('country_code_v', encodeBase64(countryCode));
    notifyServerSelected(serverId: id, protocol: 'v2ray');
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
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      Get.find<V2rayVpnController>().getV2rayVpnData();
      checkAuthAndFetchProfile();
    });
  }


  @override
  Widget build(BuildContext context) {
    return GetBuilder<V2rayVpnController>(
        builder: (v2rayVpnController) {
          return GetBuilder<ProfileController>(
            builder: (profileController) {
              return Scaffold(
                backgroundColor: AppColors.appBgColor,
                appBar: AppBar(
                  centerTitle: true,
                  backgroundColor: AppColors.appBgColor,
                  elevation: 0,
                  automaticallyImplyLeading: false,
                  leading:  IconButton(
                    onPressed: () { Get.back(); },
                    icon: const Icon(Icons.arrow_back, color: Colors.white, size: 24),
                  ),
                  title: Text(
                    "VPN Locations".tr,
                    style: GoogleFonts.poppins(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.w600
                    ),
                  ),
                ),

                body: Container(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        AppColors.appBgColor,
                        AppColors.appBgColor,
                        AppColors.appBgColor
                      ],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                  ),
                  child: SafeArea(
                    child: Column(
                      children: [
                        // Search Field
                        Padding(
                          padding: const EdgeInsets.all(16.0),
                          child: TextField(
                            controller: _searchController,
                            onChanged: (value) {
                              setState(() {
                                _searchQuery = value.toLowerCase();
                              });
                            },
                            style: GoogleFonts.poppins(color: Colors.white),
                            decoration: InputDecoration(
                              hintText: 'Search locations...'.tr,
                              hintStyle: GoogleFonts.roboto(
                                fontSize: 16,
                                color: Colors.white70,
                              ),
                              prefixIcon: const Icon(Icons.search, color: Colors.white),
                              suffixIcon: _searchQuery.isNotEmpty
                                  ? IconButton(
                                      icon: const Icon(Icons.clear, color: Colors.white),
                                      onPressed: () {
                                        setState(() {
                                          _searchController.clear();
                                          _searchQuery = '';
                                        });
                                      },
                                    )
                                  : null,
                              filled: true,
                              fillColor: Colors.white.withValues(alpha: 0.08),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                                borderSide: BorderSide.none,
                              ),
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 12,
                              ),
                            ),
                          ),
                        ),

                        Expanded(
                          child: GetBuilder<V2rayVpnController>(
                            builder: (v2rayVpnController) {
                              final isLoading = v2rayVpnController.isLoadingV2rayVpn;
                              final vpnServers = v2rayVpnController.vpnServers;

                              if (isLoading) {
                                return Center(
                                  child: CircularProgressIndicator(color: AppColors.appPrimaryColor,
                                    strokeWidth: 2,),
                                );
                              }

                              return FutureBuilder<String>(
                                future: Future.value(Get.find<AuthController>().getAuthToken()),
                                builder: (context, snapshot) {
                                  final token = snapshot.data ?? '';
                                  final isLoggedIn = token.isNotEmpty;

                                  final sortedServers = List.from(vpnServers);
                                  sortServersByLoad(sortedServers);

                                  // Filter servers based on search query
                                  final filteredServers = _searchQuery.isEmpty
                                      ? sortedServers
                                      : sortedServers.where((server) {
                                          return server.name.toLowerCase().contains(_searchQuery) ||
                                                 server.cityName.toLowerCase().contains(_searchQuery) ||
                                                 server.countryCode.toLowerCase().contains(_searchQuery);
                                        }).toList();

                                  if (filteredServers.isEmpty) {
                                    return Center(
                                      child: Text(
                                        _searchQuery.isEmpty ? "No servers found".tr : "No matching servers found".tr,
                                        style: GoogleFonts.poppins(color: Colors.white),
                                      ),
                                    );
                                  }

                                  return ListView.builder(
                                    itemCount: filteredServers.length,
                                    shrinkWrap: true,
                                    physics: const BouncingScrollPhysics(),
                                    itemBuilder: (context, index) {
                                      final item = filteredServers[index];
                                      final countryCode = item.countryCode.toLowerCase();
                                      final profileData = profileController.profileData;
                                      final isPremiumUser = profileController.isPremiumActive(profileData);
                                      final isLocked = item.isPremium && (!isLoggedIn || !isPremiumUser);

                                      return Padding(
                                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                                        child: GestureDetector(
                                          onTap: () async {
                                            if (item.isPremium) {
                                              // Check if user is logged in
                                              if (token.isEmpty) {
                                                // Not logged in - navigate to login screen
                                                Get.to(() => SignInScreen(), transition: Transition.fadeIn);
                                              } else {
                                                // Logged in - check if premium
                                                final profileData = profileController.profileData;
                                                final isPremiumUser = profileController.isPremiumActive(profileData);
                                                if (isPremiumUser) {
                                                  // Premium user - allow connection
                                                  await saveV2rayServerData(
                                                    item.id,
                                                    item.name,
                                                    item.config,
                                                    item.isPremium.toString(),
                                                    countryCode,
                                                  );
                                                  AppToast.showToast(msg: 'Server saved'.tr, backgroundColor: Colors.green, textColor: Colors.white);
                                                  // Return to previous screen without forcing selection
                                                  Get.offAll(()=> V2HomeScreen(),transition: Transition.leftToRight);
                                                } else {
                                                  // Logged in but not premium
                                                  await profileController.cancelIfTrialExpired(
                                                    refreshProfile: true,
                                                    notifyUser: true,
                                                  );
                                                  Get.to(() => InAppPurchaseScreen(), transition: Transition.rightToLeftWithFade);
                                                }
                                              }
                                            } else {
                                              // Free server - allow connection
                                              await saveV2rayServerData(
                                                item.id,
                                                item.name,
                                                item.config,
                                                item.isPremium.toString(),
                                                countryCode,
                                              );
                                              AppToast.showToast(msg: 'Server saved'.tr, backgroundColor: Colors.green, textColor: Colors.white);
                                              // Return to previous screen without forcing selection
                                              Get.offAll(()=> V2HomeScreen(),transition: Transition.leftToRight);
                                            }
                                          },
                                          child: Container(
                                            decoration: BoxDecoration(
                                              border: Border.all(
                                                color: Colors.white.withValues(alpha: 0.12),
                                              ),
                                              borderRadius: BorderRadius.circular(12),
                                            ),
                                            clipBehavior: Clip.antiAlias,
                                            child: Material(
                                              color: AppColors.appBgColor,
                                              child: ListTile(
                                              contentPadding: const EdgeInsets.symmetric(horizontal: 16,vertical: 8),
                                              leading: ClipOval(
                                                child: Image.asset(
                                                  "assets/flags/$countryCode.png",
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
                                              title: Column(
                                                crossAxisAlignment: CrossAxisAlignment.start,
                                                children: [
                                                  Text(
                                                    item.name,
                                                    style: GoogleFonts.poppins(
                                                      color: Colors.white,
                                                      fontSize: 16,
                                                      fontWeight: FontWeight.w600,
                                                    ),
                                                  ),
                                                  Text(
                                                    item.cityName,
                                                    style: GoogleFonts.poppins(
                                                      color: Colors.white70,
                                                      fontSize: 15,
                                                      fontWeight: FontWeight.w400,
                                                    ),
                                                  ),
                                                ],
                                              ),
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
                                },
                              );
                            },
                          ),
                        ),


                      ],
                    ),
                  ),
                ),

              );
            },
          );
        }
    );
  }


}
