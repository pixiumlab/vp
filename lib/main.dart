import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:get/get.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:iyfvpn/utils/app_platform.dart';
import 'package:iyfvpn/utils/desktop_navigation.dart';
import 'package:iyfvpn/ads/app_lifecycle_reactor.dart';
import 'package:iyfvpn/controller/profile_controller.dart';
import 'package:iyfvpn/data/repository/vpn_session_repo.dart';
import 'package:iyfvpn/localization/app_locale.dart';
import 'package:iyfvpn/localization/app_translations.dart';
import 'package:iyfvpn/screen/splash/splash_screen.dart';
import 'package:iyfvpn/utils/app_colors.dart';
import 'di_container.dart' as di;

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.light,
    statusBarBrightness: Brightness.dark,
    systemNavigationBarColor: Color(0xFF02101F),
    systemNavigationBarIconBrightness: Brightness.light,
  ));
  if (AppPlatform.isDesktop) {
    unawaited(SystemChrome.setPreferredOrientations([
      DeviceOrientation.portraitUp,
      DeviceOrientation.portraitDown,
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]));
  } else {
    unawaited(SystemChrome.setPreferredOrientations([
      DeviceOrientation.portraitUp,
      DeviceOrientation.portraitDown,
    ]));
    unawaited(MobileAds.instance.initialize());
  }
  unawaited(di.init());
  if (AppPlatform.isDesktop) {
    await ensureDesktopV2RayOnly();
  }
  final locale = await AppLocale.saved();
  runApp(PureTunnel(initialLocale: locale));
}

class PureTunnel extends StatefulWidget {
  final Locale initialLocale;

  const PureTunnel({super.key, required this.initialLocale});

  @override
  State<PureTunnel> createState() => _PureTunnelState();
}

class _PureTunnelState extends State<PureTunnel> with WidgetsBindingObserver {
  late final AppLifecycleReactor _appLifecycleReactor;
  Timer? _heartbeatTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _appLifecycleReactor = AppLifecycleReactor();
    if (!AppPlatform.isDesktop) {
      _appLifecycleReactor.listenToAppStateChanges();
    }
    _pingActive();
    _heartbeatTimer = Timer.periodic(const Duration(minutes: 1), (_) => _pingActive());
  }

  @override
  void dispose() {
    _heartbeatTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _pingActive();
      if (AppPlatform.isDesktop && Get.isRegistered<ProfileController>()) {
        Get.find<ProfileController>().cancelIfTrialExpired(
          refreshProfile: true,
          notifyUser: true,
        );
      }
    }
  }

  void _pingActive() {
    if (Get.isRegistered<VpnSessionRepo>()) {
      Get.find<VpnSessionRepo>().heartbeat();
    }
  }

  @override
  Widget build(BuildContext context) {
    return GetMaterialApp(
      navigatorKey: Get.key,
      title: 'iyfvpn',
      debugShowCheckedModeBanner: false,
      translations: AppTranslations(),
      locale: widget.initialLocale,
      fallbackLocale: AppLocale.en,
      supportedLocales: const [AppLocale.en, AppLocale.zh],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: ThemeData(
        brightness: Brightness.dark,
        primaryColor: AppColors.appPrimaryColor,
        scaffoldBackgroundColor: AppColors.appBgColor,
        canvasColor: AppColors.appBgColor,
        fontFamily: 'SF Pro',
        colorScheme: const ColorScheme.dark(
          surface: AppColors.appBgColor,
          primary: AppColors.appPrimaryColor,
          onPrimary: AppColors.appOnPrimaryColor,
          onSurface: Colors.white,
        ),
        appBarTheme: const AppBarTheme(
          backgroundColor: AppColors.appBgColor,
          foregroundColor: Colors.white,
          elevation: 0,
          surfaceTintColor: AppColors.appBgColor,
          iconTheme: IconThemeData(color: Colors.white),
        ),
        dialogTheme: const DialogThemeData(
          backgroundColor: AppColors.appBgColor,
        ),
        drawerTheme: const DrawerThemeData(
          backgroundColor: AppColors.appBgColor,
        ),
        iconTheme: const IconThemeData(color: Colors.white),
      ),
      home: const SplashScreen(),
    );
  }
}
