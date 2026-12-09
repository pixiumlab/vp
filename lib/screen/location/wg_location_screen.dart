import '../../utils/app_colors.dart';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:iyfvpn/utils/app_toast.dart';
import '../../controller/wireguard_vpn_controller.dart';
import '../../controller/auth_controller.dart';
import '../../controller/profile_controller.dart';
import '../../utils/server_load.dart';
import '../../utils/vpn_config_codec.dart';
import '../home/wg_home_screen.dart';
import '../auth/signin_screen.dart';
import '../in_app_purchase/in_app_purchase_screen.dart';

class WgLocationScreen extends StatefulWidget {
  const WgLocationScreen({super.key});

  @override
  State<WgLocationScreen> createState() => _WgLocationScreenState();
}

class _WgLocationScreenState extends State<WgLocationScreen> {
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';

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

  Future<void> saveWireGuardServerData(
      dynamic serverId,
      dynamic host,
      String serverName,
      String serverAddress,
      String config,
      String isPremium,
      String countryCode,
      ) async {
    SharedPreferences prefs = await SharedPreferences.getInstance();

    String encodeBase64(String input) => base64Encode(utf8.encode(input));
    final id = serverId is int ? serverId : int.tryParse('$serverId') ?? 0;
    await prefs.setInt('id', id);
    await prefs.setString('host', host?.toString() ?? '');
    await prefs.setString('name_w', encodeBase64(serverName));
    await prefs.setString('address_w', encodeBase64(serverAddress));
    await prefs.setString('link_w', protectStored(config));
    await prefs.setString('isPremium_w', encodeBase64(isPremium));
    await prefs.setString('country_code_w', encodeBase64(countryCode));
    notifyServerSelected(serverId: id, protocol: 'wireguard');
  }

  @override
  void initState() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      Get.find<WireGuardVpnController>().getWireGuardVpnData();
    });
    checkAuthAndFetchProfile();
    super.initState();
  }

  @override
  void dispose() {
    try { _searchController.dispose(); } catch (_) {}
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GetBuilder<WireGuardVpnController>(
        builder: (wireGuardVpnController) {
          return Scaffold(
            backgroundColor: AppColors.appBgColor,
            body: Container(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    AppColors.appBgColor,
                    AppColors.appBgColor,
                    AppColors.appBgColor,
                  ],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
              ),
              child: SafeArea(
                child: Column(
                  children: [

                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                      child: Row(
                        children: [
                          IconButton(
                            onPressed: () { Get.back(); },
                            icon: const Icon(Icons.arrow_back, color: Colors.white, size: 24),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            "VPN Locations".tr,
                            style: GoogleFonts.aBeeZee(
                                color: Colors.white,
                                fontSize: 16,
                                fontWeight: FontWeight.w600
                            ),
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 16),

                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: TextField(
                        controller: _searchController,
                        onChanged: (value) {
                          setState(() {
                            _searchQuery = value.toLowerCase();
                          });
                        },
                        decoration: InputDecoration(
                          filled: true,
                          fillColor: const Color(0xFF0C2C4A),
                          hintText: "Search servers...".tr,
                          hintStyle: TextStyle(color: Colors.grey[500]),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide.none,
                          ),
                          prefixIcon: const Icon(Icons.search, color: Colors.white, size: 20),
                        ),
                        style: GoogleFonts.poppins(color: Colors.white, fontSize: 14),
                      ),
                    ),

                    const SizedBox(height: 8),


                    Expanded(
                      child: GetBuilder<WireGuardVpnController>(
                        builder: (wireGuardVpnController) {
                          final isLoading = wireGuardVpnController.isLoadingWireGuardVpn;
                          final vpnServers = wireGuardVpnController.vpnServers;

                          if (isLoading) return Center(child: CircularProgressIndicator(color: Colors.green, strokeWidth: 2));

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

                              // In build, before ListView.builder, update premium logic:
                              return GetBuilder<ProfileController>(builder: (profileController) {
                                final profileData = profileController.profileData;
                                final isPremiumUser = profileController.isPremiumActive(profileData);

                                return ListView.builder(
                                  itemCount: filteredServers.length,
                                  shrinkWrap: true,
                                  physics: const BouncingScrollPhysics(),
                                  itemBuilder: (context, index) {
                                    final item = filteredServers[index];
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
                                            final isPremiumUser = profileController.isPremiumActive(profileData);
                                            if (isPremiumUser) {
                                              await saveWireGuardServerData(
                                                item.id,
                                                item.host,
                                                item.name,
                                                item.address ?? '',
                                                item.config ?? '',
                                                item.isPremium.toString(),
                                                countryCode,
                                              );
                                              AppToast.showToast(msg: 'Server saved'.tr, backgroundColor: Colors.green, textColor: Colors.white);
                                              Get.offAll(() => WGHomeScreen(), transition: Transition.fadeIn);
                                            } else {
                                              await profileController.cancelIfTrialExpired(
                                                refreshProfile: true,
                                                notifyUser: true,
                                              );
                                              Get.to(() => InAppPurchaseScreen(), transition: Transition.rightToLeftWithFade);
                                            }
                                          } else {
                                            await saveWireGuardServerData(
                                              item.id,
                                              item.host,
                                              item.name,
                                              item.address ?? '',
                                              item.config ?? '',
                                              item.isPremium.toString(),
                                              countryCode,
                                            );
                                            AppToast.showToast(msg: 'Server saved'.tr, backgroundColor: Colors.green, textColor: Colors.white);
                                            Get.offAll(() => WGHomeScreen(), transition: Transition.fadeIn);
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
                                                const SizedBox(height: 4),
                                                Text(
                                                  item.cityName,
                                                  style: GoogleFonts.poppins(
                                                    color: Colors.white70,
                                                    fontSize: 14,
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
                              });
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
        }
    );
  }

}

