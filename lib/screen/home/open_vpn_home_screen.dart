import 'dart:async';
import 'dart:convert';
import 'dart:developer';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:iyfvpn/utils/app_toast.dart';
import 'package:get/get.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:http/http.dart' as http;
import 'package:openvpn_flutter/openvpn_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../ads/ads_service.dart';
import '../../ads/home_ad_footer.dart';
import '../../controller/app_setting_controller.dart';
import '../../controller/open_vpn_controller.dart';
import '../../controller/vpn_link_controller.dart';
import '../../utils/app_colors.dart';
import '../../utils/app_platform.dart';
import '../../utils/desktop_navigation.dart';
import '../../utils/vpn_config_codec.dart';
import '../../data/repository/vpn_session_repo.dart';
import '../../widget/vpn_home_scaffold.dart';
import '../location/open_vpn_location_screen.dart';

enum VPNStatus { disconnected, connecting, connected, disconnecting }

class OpenVpnHomeScreen extends StatefulWidget {
  const OpenVpnHomeScreen({super.key});

  @override
  State<OpenVpnHomeScreen> createState() => _OpenVpnHomeScreenState();
}

class _OpenVpnHomeScreenState extends State<OpenVpnHomeScreen>
    with TickerProviderStateMixin, WidgetsBindingObserver {

  late AnimationController _waveController;
  late AnimationController _waveScaleController;

// State variables
  String serverName = '';
  String username = '';
  String password = '';

  dynamic id;
  dynamic config;
  dynamic isPremium;
  String? countryCode;
  bool isConnect = false;
  bool isProcessing = false;
  bool _stopping = false;
  bool _waveVisible = false;
  bool _closingWave = false;

  // Network ping
  double? pingMs;
  bool loading = false;

  // Selected location
  String _selectedCountry = 'Select location';
  String _selectedFlag = '🌍';

  // IP addresses
  String publicIP = 'Loading...';
  String vpnIP = 'Not Connected';
  bool isLoadingIP = false;

  late OpenVPN engine;
  VpnStatus? status;
  VPNStage? stage;

  //ads

  InterstitialAd? _interstitialAd;

  void _createInterstitialAd() {
    final unitId = AdHelper.interstitialAdUnitId;
    if (unitId.isEmpty) {
      if (kDebugMode) print('Interstitial ad unit id missing - skipping load');
      return;
    }
    InterstitialAd.load(
        adUnitId: unitId,
        request: const AdRequest(),
        adLoadCallback: InterstitialAdLoadCallback(
          onAdLoaded: (InterstitialAd ad) {
            if (kDebugMode) {
              print('$ad loaded');
            }
            _interstitialAd = ad;
            _interstitialAd!.setImmersiveMode(true);
          },
          onAdFailedToLoad: (LoadAdError error) {
            if (kDebugMode) {
              print('InterstitialAd failed to load: $error.');
            }
            _interstitialAd = null;
          },
        ));
  }

  Future<void> _showInterstitialAd() async {
    final appCtrl = Get.isRegistered<AppSettingController>()
        ? Get.find<AppSettingController>()
        : null;
    if (appCtrl == null ||
        !appCtrl.shouldShowInterstitial ||
        AdHelper.interstitialAdUnitId.isEmpty) {
      return;
    }

    final ad = _interstitialAd;
    if (ad == null) {
      log('Warning: attempt to show interstitial before loaded.');
      return;
    }

    final done = Completer<void>();
    ad.fullScreenContentCallback = FullScreenContentCallback(
      onAdShowedFullScreenContent: (InterstitialAd shown) =>
          log('ad onAdShowedFullScreenContent.'),
      onAdDismissedFullScreenContent: (InterstitialAd shown) {
        log('$shown onAdDismissedFullScreenContent.');
        shown.dispose();
        _createInterstitialAd();
        if (!done.isCompleted) done.complete();
      },
      onAdFailedToShowFullScreenContent: (InterstitialAd shown, AdError error) {
        log('$shown onAdFailedToShowFullScreenContent: $error');
        shown.dispose();
        _createInterstitialAd();
        if (!done.isCompleted) done.complete();
      },
    );
    _interstitialAd = null;
    try {
      await ad.show();
      await done.future;
    } catch (_) {
      if (!done.isCompleted) done.complete();
    }
  }

  @override
  void initState() {
    super.initState();
    if (AppPlatform.isDesktop) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        navigateToVpnHome(replaceAll: true);
      });
      return;
    }

    _initializeApp();

    // Fetch public IP on start
    _fetchPublicIP();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      engine = OpenVPN(
        onVpnStatusChanged: (data) {
          if (!mounted) return;
          setState(() {
            status = data;
          });
        },
        onVpnStageChanged: (data, raw) {
          final link = VpnLinkController.ensure;
          final dropped = data == VPNStage.disconnected || data == VPNStage.denied || data == VPNStage.error;
          if (data == VPNStage.connected) {
            link.note(phase: VpnPhase.on, protocol: 'openvpn');
          } else if (dropped) {
            link.note(phase: VpnPhase.off, protocol: 'openvpn');
          } else if (link.phase != VpnPhase.on) {
            link.note(phase: VpnPhase.connecting, protocol: 'openvpn');
          }
          if (!mounted) return;
          setState(() {
            stage = data;
            if (dropped) vpnIP = 'Not Connected';
          });
          if (data == VPNStage.connected) {
            _openWave();
            _fetchVpnIP();
            if (mounted) setState(() {});
          } else if (dropped) {
            _closeWave();
          }
        },
      );

      engine.initialize(
        lastStage: (stage) {
          if (stage == VPNStage.connected) {
            VpnLinkController.ensure.note(phase: VpnPhase.on, protocol: 'openvpn');
          }
          if (!mounted) return;
          setState(() {
            this.stage = stage;
          });
        },
        lastStatus: (status) {
          setState(() {
            this.status = status;
          });
        },
      );
    });

    _waveController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 5600),
    );
    _waveScaleController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 520),
    );

    //ads
    // Only initialize ads if AppSettingController indicates admob is enabled
    AppSettingController? appCtrl = Get.isRegistered<AppSettingController>() ? Get.find<AppSettingController>() : null;

    if (appCtrl != null && appCtrl.shouldShowInterstitial) {
      _createInterstitialAd();
    }
  }

  void _openWave() {
    _closingWave = false;
    _waveVisible = true;
    if (!_waveController.isAnimating) {
      _waveController.repeat();
    }
    if (_waveScaleController.value < 1) {
      _waveScaleController.forward();
    }
  }

  Future<void> _closeWave() async {
    if (_closingWave || !_waveVisible) return;
    _closingWave = true;
    try {
      await _waveScaleController.animateTo(
        0,
        duration: const Duration(milliseconds: 520),
        curve: Curves.easeInCubic,
      );
    } catch (_) {}
    _waveController.stop();
    _closingWave = false;
    if (!mounted) return;
    setState(() => _waveVisible = false);
  }

  @override
  void dispose() {
    // Clean up lifecycle observer and ads
    try {
      WidgetsBinding.instance.removeObserver(this);
    } catch (_) {}
    _interstitialAd?.dispose();
    try {
      _waveController.dispose();
      _waveScaleController.dispose();
    } catch (_) {}
    super.dispose();
  }

  Widget _buildBottomBanner() => const HomeAdFooter();

  Future<void> _initializeApp() async {
    try {
      final controller = Get.find<OpenVpnController>();

      // Load config from SharedPreferences
      await _loadConfigData();

      // If no config or server name is loaded, fetch server data and auto-select
      if (config.isEmpty || serverName.isEmpty) {
        if (kDebugMode) {
          print('No server selected. Fetching server list...');
        }

        // Fetch server list from API; do not auto-save or auto-select
        await controller.getOpenVpnData();

        // If no servers available, inform the user
        if (controller.vpnServers.isEmpty) {
          AppToast.showToast(
            msg: "No VPN servers available.".tr,
            toastLength: Toast.LENGTH_SHORT,
            gravity: ToastGravity.BOTTOM,
            backgroundColor: Colors.red,
            textColor: Colors.white,
            fontSize: 16.0,
          );
        }
      } else {
        if (kDebugMode) {
          print('Server already selected: $serverName');
        }

        // Still fetch servers for quick connect list (we don't store them locally)
        await controller.getOpenVpnData();
      }

      setState(() {});
    } catch (e) {
      if (kDebugMode) {
        print('Error during app initialization: $e');
      }
    }
  }

  Future<void> _loadConfigData() async {
    try {
      SharedPreferences prefs = await SharedPreferences.getInstance();

      id = prefs.getInt('id');
      serverName = _decodeBase64(prefs.getString('name_O'));
      username = _decodeBase64(prefs.getString('username_O'));
      password = _decodeBase64(prefs.getString('password_O'));
      config = _decodeBase64(prefs.getString('link_O'));
      isPremium = _decodeBase64(prefs.getString('isPremium_O'));
      countryCode = _decodeBase64(prefs.getString('country_code_O'));

      // Update selected country and flag
      if (serverName.isNotEmpty) {
        _selectedCountry = serverName;
        _selectedFlag = _getFlagEmoji(countryCode ?? '');
      }

      if (kDebugMode) {
        print('Loaded id: $id');
        print('Loaded server: $serverName');
        print('Config length: ${config?.length ?? 0}');
      }

      // If any required data is missing, don't validate yet
      if (serverName.isEmpty || config == null || config.toString().isEmpty) {
        if (kDebugMode) {
          print('Missing server data. Will fetch from API...');
        }
        return;
      }

      setState(() {});
    } catch (e) {
      if (kDebugMode) {
        print('Error loading server data: $e');
      }
    }
  }

  String _decodeBase64(String? value) => revealStored(value);


  String _getFlagEmoji(String countryCode) {
    if (countryCode.isEmpty) return '🌍';

    // Convert country code to flag emoji
    final code = countryCode.toUpperCase();
    if (code.length != 2) return '🌍';

    return String.fromCharCode(code.codeUnitAt(0) + 127397) +
        String.fromCharCode(code.codeUnitAt(1) + 127397);
  }

  // Fetch IP Address from API
  Future<void> _fetchPublicIP() async {
    if (isLoadingIP) return;

    setState(() {
      isLoadingIP = true;
      publicIP = 'Loading...';
    });

    try {
      final response = await http.get(
        Uri.parse('https://api.ipify.org?format=json'),
      ).timeout(const Duration(seconds: 5));

      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        setState(() {
          publicIP = data['ip'] ?? 'Unknown';
          isLoadingIP = false;
        });
        if (kDebugMode) {
          print('Public IP fetched: $publicIP');
        }
      } else {
        throw Exception('Failed to fetch IP');
      }
    } catch (e) {
      try {
        final response = await http.get(
          Uri.parse('https://api.my-ip.io/ip'),
        ).timeout(const Duration(seconds: 5));

        if (response.statusCode == 200) {
          setState(() {
            publicIP = response.body.trim();
            isLoadingIP = false;
          });
        } else {
          throw Exception('Failed to fetch IP from fallback');
        }
      } catch (fallbackError) {
        if (kDebugMode) {
          print('Error fetching IP: $e, Fallback error: $fallbackError');
        }
        setState(() {
          publicIP = 'Unavailable';
          isLoadingIP = false;
        });
      }
    }
  }

  // Fetch VPN IP Address (when connected)
  Future<void> _fetchVpnIP() async {
    final isConnected = stage == VPNStage.connected;
    if (!isConnected) return;

    try {
      final response = await http.get(
        Uri.parse('https://api.ipify.org?format=json'),
      ).timeout(const Duration(seconds: 5));

      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        vpnIP = data['ip'] ?? 'Unknown';
        VpnLinkController.ensure.rememberIp(vpnIP);
        if (mounted) setState(() {});
        if (kDebugMode) {
          print('VPN IP fetched: $vpnIP');
        }
      }
    } catch (e) {
      try {
        final response = await http.get(
          Uri.parse('https://api.my-ip.io/ip'),
        ).timeout(const Duration(seconds: 5));

        if (response.statusCode == 200) {
          vpnIP = response.body.trim();
          VpnLinkController.ensure.rememberIp(vpnIP);
          if (mounted) setState(() {});
        }
      } catch (fallbackError) {
        if (kDebugMode) {
          print('Error fetching VPN IP: $e, Fallback error: $fallbackError');
        }
        setState(() {
          vpnIP = 'Unavailable';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return VpnHomeScaffold(
      bottomNavigationBar: _buildBottomBanner(),
      body: SafeArea(
        top: false,
        child: SingleChildScrollView(
          child: Column(
            children: [
              _buildTopSection(),
              const SizedBox(height: 20),
              _buildLocationCard(),
              const SizedBox(height: 12),
              _buildIpInfoCard(),
              const SizedBox(height: 20),
            ],
          ),
        ),
      ),
    );
  }


  // Build Top Section
  Widget _buildTopSection() {
    final isConnected = stage == VPNStage.connected;
    final isDisconnected = stage == VPNStage.disconnected;
    final isDisconnecting = stage == VPNStage.disconnecting;
    final isConnecting = !isConnected && !isDisconnected && !isDisconnecting;

    final Color statusColor = isConnected
        ? AppColors.appPrimaryColor
        : isConnecting
        ? const Color(0xFFFFB84D)
        : const Color(0xFFE7F6FF);

    final String statusText = checkVPNStage(stage);

    final IconData statusIcon = isConnected
        ? Icons.check_circle
        : isConnecting
        ? Icons.autorenew
        : Icons.error_outline;

    return Padding(
      padding: const EdgeInsets.only(top: 20),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(statusIcon, color: statusColor, size: 24),
              const SizedBox(width: 8),
              Text(
                statusText.tr,
                style: TextStyle(
                  color: statusColor,
                  fontWeight: FontWeight.bold,
                  fontSize: 22,
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),
          SizedBox(
            height: 145,
            width: double.infinity,
            child: Stack(
              alignment: Alignment.center,
              clipBehavior: Clip.none,
              children: [
                if (_waveVisible)
                  Positioned(
                    width: 300,
                    height: 300,
                  child: IgnorePointer(
                    child: ScaleTransition(
                      alignment: Alignment.center,
                      scale: _waveScaleController,
                      child: AnimatedBuilder(
                        animation: _waveController,
                        builder: (context, _) {
                          return CustomPaint(
                            size: const Size(300, 300),
                            painter: GlowPainter(
                              color: statusColor,
                              progress: _waveController.value,
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                  ),
                _buildPowerButton(statusColor, isConnected, isConnecting),
              ],
            ),
          ),
          if (_waveVisible) const SizedBox(height: 80),
        ],
      ),
    );
  }

  // Build Power Button
  Widget _buildPowerButton(Color statusColor, bool isConnected, bool isConnecting) {
    return GestureDetector(
      onTap: () async {
        final live = isConnect ||
            _waveVisible ||
            (stage != null &&
                stage != VPNStage.disconnected &&
                stage != VPNStage.denied &&
                stage != VPNStage.error);
        if (live) {
          if (_stopping) return;
          _stopping = true;
          unawaited(_closeWave());
          try {
            engine.disconnect();
            Get.find<VpnSessionRepo>().notifyDisconnect(serverId: id, protocol: 'openvpn');
            AppToast.showToast(
              msg: "VPN Disconnected".tr,
              backgroundColor: Colors.red,
              textColor: Colors.white,
              fontSize: 16.0,
            );
          } catch (e) {
            if (kDebugMode) print('Disconnect error: $e');
          } finally {
            _stopping = false;
            if (mounted) setState(() => isProcessing = false);
          }
          return;
        }

        if (isProcessing) return;

        setState(() {
          isProcessing = true;
        });

        try {
            if (config == null || config.toString().trim().isEmpty) {
              AppToast.showToast(
                msg: "No server selected. Please select a server.".tr,
                backgroundColor: Colors.orange,
                textColor: Colors.white,
                fontSize: 16.0,
              );
              return;
            }

            await _showInterstitialAd();

            final configs = asOpenVpnProfile(config);
            if (configs.isEmpty) {
              AppToast.showToast(
                msg: "Invalid OpenVPN config.".tr,
                backgroundColor: Colors.red,
                textColor: Colors.white,
                fontSize: 16.0,
              );
              return;
            }

            Future<void> performConnect() async {
              engine.connect(
                configs,
                serverName,
                username: username,
                password: password,
                certIsRequired: true,
                bypassPackages: null,
              );
              Get.find<VpnSessionRepo>().notifyConnect(serverId: id, protocol: 'openvpn');
            }

            try {
              await performConnect();
            } catch (e) {
              if (kDebugMode) print('Connect failed: $e');
              AppToast.showToast(
                  msg: 'Connect failed: @error'.trParams({'error': '$e'}), backgroundColor: Colors.red);
            }
        } catch (e) {
          if (kDebugMode) print('Connection error: $e');
          AppToast.showToast(
            msg: 'Operation failed: @error'.trParams({'error': '$e'}),
            backgroundColor: Colors.red,
            textColor: Colors.white,
            fontSize: 16.0,
          );
        } finally {
          setState(() {
            isProcessing = false;
          });
        }
      },
      child: Container(
        width: 145,
        height: 145,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: AppColors.appBgColor,
          border: Border.all(
            color: statusColor.withValues(alpha: isConnected ? 0.4 : 0.2),
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.08),
              blurRadius: 20,
              offset: const Offset(0, 10),
            ),
          ],
        ),
        child: Padding(
          padding: const EdgeInsets.all(8.0),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 300),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: isConnected
                    ? [
                  AppColors.appPrimaryColor.withValues(alpha: 0.37),
                  AppColors.appPrimaryColor
                ]
                    : [const Color(0xFF0A3048), const Color(0xFF1788A4)],
              ),
            ),
            child: Icon(
              Icons.power_settings_new,
              color: isConnected ? AppColors.appOnPrimaryColor : AppColors.appPrimaryColor,
              size: 55,
            ),
          ),
        ),
      ),
    );
  }

  // Build Location Card
  Widget _buildLocationCard() {
    return _cardWrapper(
      child: ListTile(
        leading: Container(
          width: 50,
          height: 50,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: const Color(0xFF0C2C4A),
          ),
          child: Center(
            child: Text(
              _selectedFlag,
              style: const TextStyle(fontSize: 28),
            ),
          ),
        ),
        title: Text(
          "Selected location".tr,
          style: const TextStyle(color: Color(0xFFD6E7F5), fontSize: 12, fontWeight: FontWeight.w600),
        ),
        subtitle: Text(
          _selectedCountry.tr,
          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16, color: Colors.white),
        ),
        trailing: const Icon(Icons.chevron_right, color: Colors.white70),
        onTap: () async {
          Get.to(() => OpenVpnLocationScreen(), transition: Transition.leftToRight);
        },
      ),
    );
  }

  // Build IP Info Card
  Widget _buildIpInfoCard() {
    final isConnected = stage == VPNStage.connected;

    final displayPublicIP = publicIP;
    final displayVpnIP = isConnected ? vpnIP : 'Not Connected';

    return _cardWrapper(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 15, horizontal: 20),
        child: Column(
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(
                  flex: 1,
                  child: _ipColumn("Public IP".tr, displayPublicIP),
                ),
                Icon(Icons.arrow_forward, color: AppColors.appPrimaryColor, size: 20),
                Flexible(
                  flex: 1,
                  child: _ipColumn("VPN IP".tr, displayVpnIP),
                ),
              ],
            ),
            const SizedBox(height: 8),
            // Refresh button
            TextButton.icon(
              onPressed: isLoadingIP ? null : () {
                _fetchPublicIP();
                if (isConnected) {
                  _fetchVpnIP();
                }
              },
              icon: Icon(
                Icons.refresh,
                size: 16,
                color: isLoadingIP ? const Color(0xFF8AA4B8) : AppColors.appPrimaryColor,
              ),
              label: Text(
                isLoadingIP ? 'Loading...'.tr : 'Refresh IP'.tr,
                style: TextStyle(
                  fontSize: 12,
                  color: isLoadingIP ? const Color(0xFF8AA4B8) : AppColors.appPrimaryColor,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _ipColumn(String label, String ip) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label.tr, style: const TextStyle(color: Color(0xFFD6E7F5), fontSize: 12, fontWeight: FontWeight.w600)),
        const SizedBox(height: 4),
        Text(
          ip.tr,
          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: Colors.white),
          overflow: TextOverflow.ellipsis,
          maxLines: 1,
        ),
      ],
    );
  }

  // Card Wrapper
  Widget _cardWrapper({required Widget child}) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
              color: Colors.black.withValues(alpha: 0.03),
              blurRadius: 10,
              offset: const Offset(0, 4)),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        color: const Color(0xCC0A2744),
        child: child,
      ),
    );
  }

  convertStatus(dynamic status) {
    return (status != null ? (double.parse(status.toString()) / 1024).toStringAsFixed(2) : "0.00");
  }

  checkVPNStage(dynamic stage){
    if(stage==VPNStage.prepare){
      return "Connecting".tr;
    }
    else if(stage==VPNStage.authenticating){
      return "Connecting".tr;
    }
    else if(stage==VPNStage.connecting){
      return "Connecting".tr;
    }
    else if(stage==VPNStage.authentication){
      return "Connecting".tr;
    }
    else if(stage==VPNStage.connected){
      return "Connected".tr;
    }
    else if(stage==VPNStage.disconnected){
      return "Disconnected".tr;
    }
    else if(stage==VPNStage.disconnecting){
      return "Disconnecting".tr;
    }
    else if(stage==VPNStage.denied){
      return "Connecting".tr;
    }
    else if(stage==VPNStage.error){
      return "Connecting".tr;
    }
    else if(stage==VPNStage.wait_connection){
      return "Connecting".tr;
    }
    else if(stage==VPNStage.vpn_generate_config){
      return "Connecting".tr;
    }
    else if(stage==VPNStage.get_config){
      return "Connecting".tr;
    }
    else if(stage==VPNStage.get_config){
      return "Connecting".tr;
    }
    else if(stage==VPNStage.tcp_connect){
      return "Connecting".tr;
    }
    else if(stage==VPNStage.udp_connect){
      return "Connecting".tr;
    }
    else if(stage==VPNStage.assign_ip){
      return "Connecting".tr;
    }
    else if(stage==VPNStage.resolve){
      return "Connecting".tr;
    }
    else if(stage==VPNStage.exiting){
      return "Connecting".tr;
    }
    else if(stage==VPNStage.unknown){
      return "Connecting".tr;
    }
    else{
      return "Not Connected".tr;
    }
  }

  checkTxt(dynamic stage){
    if(stage==VPNStage.connected){
      return "stop".tr;
    }
    else if(stage==VPNStage.disconnected){
      return "start".tr;
    }
    else{
      return "connecting".tr;
    }
  }

}

class ExpressVPNRipplePainter extends CustomPainter {
  final Color color;
  final Animation<double> animation;
  final VPNStatus status;

  ExpressVPNRipplePainter({
    required this.color,
    required this.animation,
    required this.status,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final maxRadius = size.width / 2;

    // Draw multiple ripple rings with different speeds
    for (int i = 0; i < 4; i++) {
      final progress = (animation.value + (i * 0.25)) % 1.0;
      final radius = maxRadius * 0.3 + (maxRadius * 0.7 * progress);

      // Calculate opacity with smooth fade out
      double opacity;
      if (progress < 0.2) {
        opacity = progress * 2.5; // Fade in
      } else if (progress > 0.8) {
        opacity = (1.0 - progress) * 5; // Fade out
      } else {
        opacity = 0.5;
      }

      opacity *= 0.4; // Overall opacity adjustment

      // Draw outer glow
      final glowPaint = Paint()
        ..color = color.withValues(alpha: opacity * 0.3)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 20
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10);

      canvas.drawCircle(center, radius, glowPaint);

      // Draw main ring
      final ringPaint = Paint()
        ..color = color.withValues(alpha: opacity)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5;

      canvas.drawCircle(center, radius, ringPaint);
    }

    // Draw pulsing background circle when connected
    if (status == VPNStatus.connected) {
      final pulseProgress = (animation.value * 2) % 1.0;
      final pulseOpacity = (1.0 - pulseProgress) * 0.15;

      final pulsePaint = Paint()
        ..color = color.withValues(alpha: pulseOpacity)
        ..style = PaintingStyle.fill;

      canvas.drawCircle(center, maxRadius * 0.65, pulsePaint);
    }

    // Draw inner accent rings
    for (int i = 0; i < 2; i++) {
      final innerProgress = (animation.value * 0.5 + (i * 0.5)) % 1.0;
      final innerRadius = maxRadius * 0.35 + (maxRadius * 0.15 * innerProgress);
      final innerOpacity = (1.0 - innerProgress) * 0.3;

      final innerPaint = Paint()
        ..color = color.withValues(alpha: innerOpacity)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5;

      canvas.drawCircle(center, innerRadius, innerPaint);
    }
  }

  @override
  bool shouldRepaint(ExpressVPNRipplePainter oldDelegate) => true;
}

// Custom painters and clippers for the wave design
class GlowPainter extends CustomPainter {
  final Color color;
  final double progress;
  GlowPainter({required this.color, this.progress = 0});

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);

    const glows = 3;
    for (var i = 0; i < glows; i++) {
      final t = (progress + i / glows) % 1.0;
      final eased = Curves.easeInOut.transform(t);
      final fade = 4 * eased * (1 - eased);
      final radius = 76 + (20 * eased);
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..style = PaintingStyle.fill
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 16)
          ..color = color.withValues(alpha: 0.16 * fade),
      );
    }

    const waves = 2;
    for (var i = 0; i < waves; i++) {
      final t = (progress + i / waves) % 1.0;
      final eased = Curves.easeInOut.transform(t);
      final fade = math.sin(eased * math.pi);
      _drawWave(
        canvas,
        center,
        84 + (52 * eased),
        progress * math.pi * 2 + i,
        0.42 * fade,
      );
    }
  }

  void _drawWave(Canvas canvas, Offset center, double radius, double phase, double alpha) {
    if (alpha < 0.015) return;
    final path = Path();
    const steps = 90;
    for (var i = 0; i <= steps; i++) {
      final angle = (i / steps) * math.pi * 2;
      final wobble = 5.0 * math.sin(angle * 6 + phase);
      final r = radius + wobble;
      final x = center.dx + r * math.cos(angle);
      final y = center.dy + r * math.sin(angle);
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    path.close();
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6
        ..strokeCap = StrokeCap.round
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4)
        ..color = color.withValues(alpha: alpha),
    );
  }

  @override
  bool shouldRepaint(covariant GlowPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.progress != progress;
}

