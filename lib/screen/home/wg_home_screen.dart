import 'dart:async';
import 'dart:convert';
import 'dart:developer';
import 'dart:math' as math hide log;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:iyfvpn/utils/app_toast.dart';
import 'package:get/get.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:http/http.dart' as http;
import 'package:iyfvpn/controller/wg_client_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wireguard_flutter/wireguard_flutter.dart';
import '../../utils/app_colors.dart';
import '../../utils/app_platform.dart';
import '../../utils/desktop_navigation.dart';
import '../../utils/vpn_config_codec.dart';
import '../../ads/ads_service.dart';
import '../../ads/home_ad_footer.dart';
import '../../controller/app_setting_controller.dart';
import '../../controller/vpn_link_controller.dart';
import '../../controller/wireguard_vpn_controller.dart';
import '../../data/repository/vpn_session_repo.dart';
import '../../widget/vpn_home_scaffold.dart';
import '../location/wg_location_screen.dart';

enum VPNStatus { disconnected, connecting, connected }

class WGHomeScreen extends StatefulWidget {
  const WGHomeScreen({super.key});

  @override
  State<WGHomeScreen> createState() => _VPNHomePageState();
}

class _VPNHomePageState extends State<WGHomeScreen>
    with TickerProviderStateMixin {
  VPNStatus _status = VPNStatus.disconnected;
  late AnimationController _waveController;
  late AnimationController _waveScaleController;

// State variables
  String serverName = '';
  String address = 'wg-connect';
  dynamic config;
  dynamic id;
  dynamic host;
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
  String _selectedCountry = 'Select Location';
  String _selectedFlag = '🌍';

  // IP addresses
  String publicIP = 'Loading...';
  String vpnIP = 'Not Connected';
  bool isLoadingIP = false;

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

    // Only initialize ads if AppSettingController indicates admob is enabled
    AppSettingController? appCtrl = Get.isRegistered<AppSettingController>() ? Get.find<AppSettingController>() : null;

    if (appCtrl != null && appCtrl.shouldShowInterstitial) {
      _createInterstitialAd();
    }

    _initializeApp();
    _initializeWireGuard();
    _setupVpnListener();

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

  // Generate random alphabetic string (only letters)
  String _generateRandomAlphabeticString(int length) {
    const chars = 'abcdefghijklmnopqrstuvwxyz';
    final random = math.Random();
    return String.fromCharCodes(
      Iterable.generate(
        length,
        (_) => chars.codeUnitAt(random.nextInt(chars.length)),
      ),
    );
  }

  Future<void> _initializeApp() async {
    try {
      final controller = Get.find<WireGuardVpnController>();

      // Load config from SharedPreferences
      await _loadConfigData();

      // If no config or server name is loaded, fetch server data but DO NOT auto-select or save any server.
      if (config.isEmpty || serverName.isEmpty) {
        if (kDebugMode) {
          print('No server selected. Fetching server list...');
        }

        // Fetch server list from API; do NOT auto-save or auto-select any server.
        await controller.getWireGuardVpnData();

        // Populate quick connect servers (take first 7 servers)
        if (controller.vpnServers.isNotEmpty) {
        }

        // If no servers available, inform the user.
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

        // Still fetch servers for quick connect list (we don't overwrite the selected server)
        await controller.getWireGuardVpnData();
        if (controller.vpnServers.isNotEmpty) {
        }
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
      host = prefs.getString('host');
      serverName = _decodeBase64(prefs.getString('name_w'));
      address = _decodeBase64(prefs.getString('address_w'));
      config = _decodeBase64(prefs.getString('link_w'));
      isPremium = _decodeBase64(prefs.getString('isPremium_w'));
      countryCode = _decodeBase64(prefs.getString('country_code_w'));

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

      // If any required data is missing, try to fetch from API
      if (serverName.isEmpty || address.isEmpty || config.isEmpty) {
        if (kDebugMode) {
          print('Missing server data. Will fetch from API...');
        }
        // Don't show error here, let _initializeApp handle it
        return;
      }

      // Validate config format
      if (!config.trim().startsWith('[Interface]')) {
        if (kDebugMode) {
          print('Invalid config format');
        }
        AppToast.showToast(
          msg: "Invalid server configuration. Please select another server.".tr,
          toastLength: Toast.LENGTH_SHORT,
          gravity: ToastGravity.BOTTOM,
          backgroundColor: Colors.red,
          textColor: Colors.white,
          fontSize: 16.0,
        );
        config = '';
        serverName = '';
        address = '';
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
    if (!isConnect) return;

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

  // WireGuard instance
  final wireGuard = WireGuardFlutter.instance;
  StreamSubscription<VpnStage>? _stageSub;

  void _initializeWireGuard() async {
    try {
      await wireGuard.initialize(interfaceName: "my_wg_vpn");
      debugPrint("WireGuard initialized successfully");
    } catch (error, stack) {
      debugPrint("Failed to initialize WireGuard: $error\n$stack");
    }
  }

  void _setupVpnListener() {
    _stageSub = wireGuard.vpnStageSnapshot.listen((event) {
      log("VPN Event: $event");
      final link = VpnLinkController.ensure;
      final dropped = event == VpnStage.disconnected ||
          event == VpnStage.noConnection ||
          event == VpnStage.denied ||
          event == VpnStage.exiting;
      if (event == VpnStage.connected) {
        link.note(phase: VpnPhase.on, protocol: 'wireguard');
      } else if (dropped) {
        link.note(phase: VpnPhase.off, protocol: 'wireguard');
      } else if (link.phase != VpnPhase.on) {
        link.note(phase: VpnPhase.connecting, protocol: 'wireguard');
      }
      if (!mounted) return;

      final opened = event == VpnStage.connected;
      setState(() {
        if (opened) {
          isConnect = true;
          _status = VPNStatus.connected;
        } else if (dropped) {
          isConnect = false;
          _status = VPNStatus.disconnected;
          vpnIP = 'Not Connected';
        } else if (_status != VPNStatus.connected) {
          isConnect = false;
          _status = VPNStatus.connecting;
        }
      });
      if (opened) {
        _openWave();
        _fetchVpnIP();
        if (mounted) setState(() {});
      } else if (dropped) {
        _closeWave();
      }
    });
  }

  Future<void> _startVpn(String configContent) async {
    // Validate config before starting VPN
    if (configContent.isEmpty || !configContent.trim().startsWith('[Interface]')) {
      AppToast.showToast(
        msg: "Invalid WireGuard config. Cannot start VPN.".tr,
        toastLength: Toast.LENGTH_SHORT,
        gravity: ToastGravity.BOTTOM,
        backgroundColor: Colors.red,
        textColor: Colors.white,
        fontSize: 16.0,
      );
      return;
    }

    // Validate that config has required fields
    String validatedConfig = _validateAndFixWireGuardConfig(configContent);

    if (validatedConfig.isEmpty) {
      AppToast.showToast(
        msg: "Invalid WireGuard config format. Please select another server.".tr,
        toastLength: Toast.LENGTH_SHORT,
        gravity: ToastGravity.BOTTOM,
        backgroundColor: Colors.red,
        textColor: Colors.white,
        fontSize: 16.0,
      );
      return;
    }

    try {
      var serverAddress = address.trim();
      if (serverAddress.isEmpty || serverAddress == 'wg-connect') {
        final endpoint = RegExp(r'Endpoint\s*=\s*([^\s]+)').firstMatch(validatedConfig);
        serverAddress = endpoint?.group(1) ?? host?.toString() ?? 'wg-connect';
      }

      await wireGuard.startVpn(
        serverAddress: serverAddress,
        wgQuickConfig: validatedConfig,
        providerBundleIdentifier: 'com.app.v2rayguardvpn.WGExtension',
      );
    } catch (error, stack) {
      debugPrint("Failed to start VPN: $error\n$stack");
      AppToast.showToast(
        msg: 'VPN connection failed: @error'.trParams({'error': error.toString()}),
        toastLength: Toast.LENGTH_SHORT,
        gravity: ToastGravity.BOTTOM,
        backgroundColor: Colors.red,
        textColor: Colors.white,
        fontSize: 16.0,
      );
    }
  }

  // Validate and fix WireGuard configuration
  String _validateAndFixWireGuardConfig(String config) {
    try {
      if (kDebugMode) {
        print('🔍 Validating WireGuard Config...');
        print('Config length: ${config.length} chars');
        print('Server host: $host');
        print('Server address: $address');
      }

      // Check for required sections
      if (!config.contains('[Interface]')) {
        if (kDebugMode) print('❌ Missing [Interface] section');
        return '';
      }

      if (!config.contains('[Peer]')) {
        if (kDebugMode) print('❌ Missing [Peer] section');
        return '';
      }

      // Split config into lines for validation and fixing
      List<String> lines = config.split('\n');
      List<String> fixedLines = [];
      bool hasPrivateKey = false;
      bool hasPublicKey = false;
      bool hasEndpoint = false;
      bool hasValidEndpoint = false;
      String? endpointLine;

      for (var line in lines) {
        String trimmedLine = line.trim();

        if (trimmedLine.startsWith('PrivateKey')) {
          hasPrivateKey = true;
          if (kDebugMode) print('✓ Found PrivateKey');
          fixedLines.add(line);
        } else if (trimmedLine.startsWith('PublicKey')) {
          hasPublicKey = true;
          if (kDebugMode) print('✓ Found PublicKey');
          fixedLines.add(line);
        } else if (trimmedLine.startsWith('Endpoint')) {
          hasEndpoint = true;
          endpointLine = trimmedLine;

          // Validate endpoint format: should be "Endpoint = IP:PORT" or "Endpoint = DOMAIN:PORT"
          RegExp endpointRegex = RegExp(r'Endpoint\s*=\s*([^\s:]+):(\d+)');
          RegExp missingHostRegex = RegExp(r'Endpoint\s*=\s*:(\d+)'); // Check for missing host

          Match? match = endpointRegex.firstMatch(trimmedLine);
          Match? missingHostMatch = missingHostRegex.firstMatch(trimmedLine);

          if (match != null) {
            String endpointHost = match.group(1)!;
            String port = match.group(2)!;
            int? portNum = int.tryParse(port);

            if (portNum != null && portNum > 0 && portNum <= 65535) {
              hasValidEndpoint = true;
              if (kDebugMode) print('✓ Valid Endpoint: $endpointHost:$port');
              fixedLines.add(line);
            } else {
              if (kDebugMode) print('⚠️ Invalid port number: $port');
              fixedLines.add(line);
            }
          } else if (missingHostMatch != null) {
            // Endpoint is missing host - try to fix it using the 'host' from SharedPreferences
            String port = missingHostMatch.group(1)!;
            int? portNum = int.tryParse(port);

            // Use 'host' variable (loaded from SharedPreferences) to fix the endpoint
            String? hostToUse = host;

            if (portNum != null && portNum > 0 && portNum <= 65535 && hostToUse != null && hostToUse.isNotEmpty) {
              String fixedEndpoint = 'Endpoint = $hostToUse:$port';
              if (kDebugMode) {
                print('🔧 Fixing Endpoint: "$trimmedLine" → "$fixedEndpoint"');
                print('   Using host from SharedPreferences: $hostToUse');
              }
              fixedLines.add(fixedEndpoint);
              hasValidEndpoint = true;
            } else {
              if (kDebugMode) {
                print('⚠️ Cannot fix Endpoint - invalid port or missing host');
                print('   Port: $port, Host available: ${hostToUse != null && hostToUse.isNotEmpty}');
              }
              fixedLines.add(line);
            }
          } else {
            if (kDebugMode) print('⚠️ Invalid Endpoint format: $trimmedLine');
            fixedLines.add(line);
          }
        } else {
          fixedLines.add(line);
        }
      }

      // Check if all required fields are present
      if (!hasPrivateKey) {
        if (kDebugMode) print('❌ Missing PrivateKey in config');
        return '';
      }

      if (!hasPublicKey) {
        if (kDebugMode) print('❌ Missing PublicKey in [Peer] section');
        return '';
      }

      if (!hasEndpoint) {
        if (kDebugMode) print('❌ Missing Endpoint in [Peer] section');
        return '';
      }

      if (!hasValidEndpoint) {
        if (kDebugMode) {
          print(' Invalid Endpoint format. Expected: "Endpoint = HOST:PORT"');
          print('   Found: $endpointLine');
          print('   Host from SharedPreferences: ${host ?? "NULL"}');
          print('   Server address: $address');
        }
        return '';
      }

      String fixedConfig = fixedLines.join('\n');

      if (kDebugMode) {
        print('✅ WireGuard config validation passed');
        if (fixedConfig != config) {
          print('📝 Config was modified to fix issues');
        }
      }

      return fixedConfig;

    } catch (e) {
      if (kDebugMode) {
        print('❌ Error validating config: $e');
      }
      return '';
    }
  }

  Future<void> _disconnect() async {
    try {
      await wireGuard.stopVpn();
    } catch (e, str) {
      debugPrint('Failed to disconnect: $e\n$str');
    }
  }

  Future<void> _toggleConnection() async {
    final live = isConnect || _status == VPNStatus.connected || _status == VPNStatus.connecting || _waveVisible;
    if (!live && isProcessing) return;
    if (live && _stopping) return;

    setState(() {
      isProcessing = true;
    });

    try {

      if (live) {
        _stopping = true;
        unawaited(_closeWave());

        await _disconnect();
        Get.find<VpnSessionRepo>().notifyDisconnect(serverId: id, protocol: 'wireguard');

        // Remove client from server if we have a client name
        SharedPreferences prefs = await SharedPreferences.getInstance();
        String? savedClientName = prefs.getString('client_name_w');


        if (savedClientName != null && savedClientName.isNotEmpty && id != null) {
          try {
            // Decode the saved client name
            String clientNameDecoded = utf8.decode(base64.decode(savedClientName));

            if (clientNameDecoded.isNotEmpty) {

              await Get.find<WgClientController>().removeClient(
                clientName: clientNameDecoded,
                serverId: id,
                protocol: 'wireguard',
              );


              // Clear saved client name after removal
              await prefs.remove('client_name_w');

            }
          } catch (e) {
              if (kDebugMode) {
                print(' Error removing client: $e');
              }
          }
        }

        AppToast.showToast(
          msg: "VPN Disconnected".tr,
          backgroundColor: Colors.red,
          textColor: Colors.white,
          fontSize: 16.0,
        );
        _stopping = false;
      } else {
        // Connect flow
        if (id == null) {

          AppToast.showToast(
            msg: "No server selected. Please select a server.".tr,
            backgroundColor: Colors.orange,
            textColor: Colors.white,
            fontSize: 16.0,
          );
          setState(() {
            isProcessing = false;
          });
          return;
        }

        setState(() {
          _status = VPNStatus.connecting;
        });

        await _showInterstitialAd();

        SharedPreferences prefs = await SharedPreferences.getInstance();
        var generatedClientName = _generateRandomAlphabeticString(6);
        final savedClientName = prefs.getString('client_name_w');
        if (savedClientName != null && savedClientName.isNotEmpty) {
          try {
            final decoded = utf8.decode(base64.decode(savedClientName));
            if (decoded.isNotEmpty) {
              generatedClientName = decoded;
            }
          } catch (_) {}
        }

        await Get.find<WgClientController>().generateClient(
          clientName: generatedClientName,
          serverId: id,
          protocol: 'wireguard',
        );

        final wgController = Get.find<WgClientController>();
        String? configContent = wgController.configContent;
        final String? clientName = wgController.clientName;
        final usedGeneratedPeer = wgController.isGenerateSuccess &&
            configContent != null &&
            configContent.trim().startsWith('[Interface]') &&
            clientName != null &&
            clientName.isNotEmpty;

        if (configContent == null || !configContent.trim().startsWith('[Interface]')) {
          final storedConfig = config?.toString() ?? '';
          if (storedConfig.trim().startsWith('[Interface]')) {
            configContent = storedConfig;
          }
        }

        if (configContent == null || configContent.trim().isEmpty) {
          AppToast.showToast(
            msg: "Failed to generate client config.".tr,
            backgroundColor: Colors.red,
            textColor: Colors.white,
          );
          setState(() {
            isProcessing = false;
            _status = VPNStatus.disconnected;
          });
          return;
        }

        if (usedGeneratedPeer) {
          await prefs.setString('client_name_w', base64.encode(utf8.encode(clientName)));
        }

        config = configContent;
        await _startVpn(configContent);
        Get.find<VpnSessionRepo>().notifyConnect(serverId: id, protocol: 'wireguard');

        // Wait a bit to check connection status
        await Future.delayed(const Duration(seconds: 2));

        setState(() {
          _status = VPNStatus.connected;
        });

        AppToast.showToast(
          msg: "VPN Connected".tr,
          backgroundColor: Colors.green,
          textColor: Colors.white,
          fontSize: 16.0,
        );
      }

    } catch (e, stackTrace) {
      if (kDebugMode) {
        print('Stack Trace:\n$stackTrace');
      }

      debugPrint('Toggle connection error: $e');
      setState(() {
        _status = VPNStatus.disconnected;
      });
      AppToast.showToast(
        msg: 'Connection failed: @error'.trParams({'error': '$e'}),
        backgroundColor: Colors.red,
        textColor: Colors.white,
        fontSize: 16.0,
      );
    } finally {
      _stopping = false;
      if (mounted) {
        setState(() {
          isProcessing = false;
        });
      }
    }
  }

  // Handle connection button tap
  Future<void> _handleConnection() async {
    await _toggleConnection();
  }

  @override
  void dispose() {
    _stageSub?.cancel();
    _interstitialAd?.dispose();
    _waveController.dispose();
    _waveScaleController.dispose();
    super.dispose();
  }

  Widget _buildBottomBanner() => const HomeAdFooter();

  String get _statusText {
    switch (_status) {
      case VPNStatus.disconnected:
        return 'Disconnected!'.tr;
      case VPNStatus.connecting:
        return 'Connecting...'.tr;
      case VPNStatus.connected:
        return 'Connected!'.tr;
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
    final isConnected = _status == VPNStatus.connected;
    final isConnecting = _status == VPNStatus.connecting;

    final Color statusColor = isConnected
        ? AppColors.appPrimaryColor
        : isConnecting
        ? const Color(0xFFFFB84D)
        : const Color(0xFFE7F6FF);

    final String statusText = _statusText;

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
      onTap: () => _handleConnection(),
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
          Get.to(() => const WgLocationScreen(), transition: Transition.leftToRight);
        },
      ),
    );
  }

  // Build IP Info Card
  Widget _buildIpInfoCard() {
    final isConnected = _status == VPNStatus.connected;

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

