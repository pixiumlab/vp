import 'dart:async';
import 'dart:convert';
import 'dart:developer';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:iyfvpn/utils/app_platform.dart';
import 'package:iyfvpn/vpn/v2ray_engine.dart';
import 'package:iyfvpn/widget/responsive_layout.dart';
import 'package:iyfvpn/utils/app_toast.dart';
import 'package:get/get.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:http/http.dart' as http;
import 'package:iyfvpn/screen/location/v2_location_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../ads/ads_service.dart';
import '../../ads/home_ad_footer.dart';
import '../../controller/app_setting_controller.dart';
import '../../controller/v2ray_vpn_controller.dart';
import '../../controller/vpn_link_controller.dart';
import '../../utils/app_colors.dart';
import '../../utils/vpn_config_codec.dart';
import '../../data/repository/vpn_session_repo.dart';
import '../../widget/vpn_home_scaffold.dart';

enum VPNStatus { disconnected, connecting, connected, disconnecting }

class V2HomeScreen extends StatefulWidget {
  const V2HomeScreen({super.key});

  @override
  State<V2HomeScreen> createState() => _VPNHomePageState();
}

class _VPNHomePageState extends State<V2HomeScreen>
    with TickerProviderStateMixin {

  late AnimationController _waveController;
  late AnimationController _waveScaleController;

  // State variables
  String serverName = '';
  dynamic config;
  dynamic id;
  dynamic isPremium;
  String? countryCode;
  bool isConnect = false;
  bool isProcessing = false;
  bool _stopping = false;
  bool _wantOff = false;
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

  final ValueNotifier<V2RayStatusModel> v2rayStatus =
      ValueNotifier(const V2RayStatusModel());

  late final V2RayEngine _v2ray;

    // Ads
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

    _v2ray = V2RayEngine(
      onStatusChanged: (status) {
        if (kDebugMode) {
          print('V2Ray status changed: ${status.state}');
        }

        if (_wantOff && status.state != 'DISCONNECTED') {
          return;
        }
        if (status.state == 'DISCONNECTED') {
          _wantOff = false;
        }

        v2rayStatus.value = status;

        final connected = status.state == 'CONNECTED';
        final disconnected = status.state == 'DISCONNECTED';
        final link = VpnLinkController.ensure;
        if (connected) {
          link.note(phase: VpnPhase.on, protocol: 'v2ray');
        } else if (disconnected) {
          link.note(phase: VpnPhase.off, protocol: 'v2ray');
        } else if (link.phase != VpnPhase.on) {
          link.note(phase: VpnPhase.connecting, protocol: 'v2ray');
        }
        if (!mounted) return;

        setState(() {
          isConnect = connected;
          if (disconnected) vpnIP = 'Not Connected';
        });
        if (connected) {
          _openWave();
          _fetchVpnIP();
          if (mounted) setState(() {});
        } else if (disconnected) {
          _closeWave();
        }
      },
    );
    _v2ray.initialize();

    _initializeApp();

    // Fetch public IP on start
    _fetchPublicIP();

    _waveController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 5600),
    );
    _waveScaleController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 520),
    );

    // Only initialize ads if AppSettingController indicates admob is enabled
    AppSettingController? appCtrl = Get.isRegistered<AppSettingController>() ? Get.find<AppSettingController>() : null;

    if (!AppPlatform.isDesktop &&
        appCtrl != null &&
        appCtrl.shouldShowInterstitial) {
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

  void _showDisconnected() {
    isConnect = false;
    vpnIP = 'Not Connected';
    VpnLinkController.ensure.note(phase: VpnPhase.off, protocol: 'v2ray');
    v2rayStatus.value = const V2RayStatusModel();
    if (mounted) setState(() {});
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
    _interstitialAd?.dispose();
    _waveController.dispose();
    _waveScaleController.dispose();
    v2rayStatus.dispose();
    super.dispose();
    }

    Widget _buildBottomBanner() => const HomeAdFooter();

  Future<void> _initializeApp() async {
    try {
      final controller = Get.find<V2rayVpnController>();

      await _loadConfigData();

      if (config.isEmpty || serverName.isEmpty) {
        if (kDebugMode) {
          print('No server selected. Fetching server list...');
        }

        await controller.getV2rayVpnData();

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

        await controller.getV2rayVpnData();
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
      serverName = _decodeBase64(prefs.getString('name_v'));
      config = _decodeBase64(prefs.getString('link_v'));
      isPremium = _decodeBase64(prefs.getString('isPremium_v'));
      countryCode = _decodeBase64(prefs.getString('country_code_v'));

      if (serverName.isNotEmpty) {
        _selectedCountry = serverName;
        _selectedFlag = _getFlagEmoji(countryCode ?? '');
      }

      if (kDebugMode) {
        print('Loaded id: $id');
        print('Loaded server: $serverName');
        print('Config length: ${config?.length ?? 0}');
      }

      if (serverName.isEmpty || config == null || config.toString().isEmpty) {
        if (kDebugMode) {
          print('Missing server data. Will fetch from API...');
        }
        return;
      }

      final validProtocols = ['vmess://', 'vless://', 'ss://', 'trojan://', 'socks://', 'http://'];
      final configStr = config.toString().trim();
      final isValidConfig = validProtocols.any((protocol) => configStr.toLowerCase().startsWith(protocol));

      if (!isValidConfig) {
        if (kDebugMode) {
          print('Invalid V2Ray config format');
        }
        config = '';
        serverName = '';
      } else {
        if (kDebugMode) {
          print('Valid V2Ray config detected');
        }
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
      // Try multiple IP check services for reliability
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
      // Fallback to alternative service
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
    if (!isConnect) return;

    try {
      final response = await http.get(
        Uri.parse('https://api.ipify.org?format=json'),
      ).timeout(const Duration(seconds: 5));

      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        setState(() {
          vpnIP = data['ip'] ?? 'Unknown';
        });
        VpnLinkController.ensure.rememberIp(vpnIP);
        if (kDebugMode) {
          print('VPN IP fetched: $vpnIP');
        }
      }
    } catch (e) {
      // Fallback to alternative service
      try {
        final response = await http.get(
          Uri.parse('https://api.my-ip.io/ip'),
        ).timeout(const Duration(seconds: 5));

        if (response.statusCode == 200) {
          setState(() {
            vpnIP = response.body.trim();
          });
          VpnLinkController.ensure.rememberIp(vpnIP);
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
      bottomNavigationBar: AppPlatform.isDesktop ? null : _buildBottomBanner(),
      body: SafeArea(
        top: false,
        child: ResponsiveVpnHomeBody(
          topSection: _buildTopSection(),
          cards: [
            _buildLocationCard(),
            _buildIpInfoCard(),
          ],
        ),
      ),
    );
  }


  // Build Top Section
  Widget _buildTopSection() {
    return ValueListenableBuilder<V2RayStatusModel>(
      valueListenable: v2rayStatus,
      builder: (context, value, child) {
        final isConnected = value.state == 'CONNECTED';
        final isConnecting = value.state == 'CONNECTING';

        final Color statusColor = isConnected
            ? AppColors.appPrimaryColor
            : isConnecting
            ? const Color(0xFFFFB84D)
            : const Color(0xFFE7F6FF);

        final String statusText = isConnected
            ? 'Protected!'.tr
            : isConnecting
            ? 'Connecting...'.tr
            : 'Disconnected'.tr;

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
                    _buildPowerButton(value, statusColor, isConnected, isConnecting),
                  ],
                ),
              ),
              if (_waveVisible) const SizedBox(height: 80),
            ],
          ),
        );
      },
    );
  }

  // Build Power Button
  Widget _buildPowerButton(
    V2RayStatusModel value,
    Color statusColor,
    bool isConnected,
    bool isConnecting,
  ) {
    return GestureDetector(
      onTap: () async {
        final live = isConnect ||
            value.state == 'CONNECTED' ||
            value.state == 'CONNECTING' ||
            value.state == 'DISCONNECTING';
        if (live) {
          if (_stopping) return;
          _stopping = true;
          _wantOff = true;
          unawaited(_closeWave());
          try {
            await _v2ray.stopV2Ray();
            _showDisconnected();
            Get.find<VpnSessionRepo>().notifyDisconnect(serverId: id, protocol: 'v2ray');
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

        if (isProcessing || isConnecting) return;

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
            _wantOff = false;

            if (kDebugMode) {
              print('Starting VPN');
            }

            final configStr = config.toString().trim();

            Future<void> performV2Connect() async {
              if (await _v2ray.requestPermission()) {
                final fullConfig = await V2RayEngine.fullConfigFromUrl(configStr);
                await _v2ray.startV2Ray(
                  remark: 'iyfvpn',
                  config: fullConfig,
                );
                Get.find<VpnSessionRepo>().notifyConnect(serverId: id, protocol: 'v2ray');
                setState(() {});
              }
            }

            try {
              await performV2Connect();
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
          final result = await Get.to(() => V2LocationScreen(),
              transition: Transition.leftToRight);
          if (kDebugMode) {
            print('V2LocationScreen returned: $result');
          }
        },
      ),
    );
  }

  // Build IP Info Card
  Widget _buildIpInfoCard() {
    return ValueListenableBuilder<V2RayStatusModel>(
      valueListenable: v2rayStatus,
      builder: (context, value, child) {
        final isConnected = value.state == 'CONNECTED';

        // Show different IPs based on connection status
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
      },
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

