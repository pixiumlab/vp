import 'dart:async';
import 'package:flutter/material.dart';
import 'package:iyfvpn/utils/app_toast.dart';
import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import '../browser/browser_home_screen.dart';
import '../controller/vpn_link_controller.dart';
import '../controller/app_setting_controller.dart';
import '../data/repository/vpn_session_repo.dart';
import '../screen/profile/profile_screen.dart';
import '../screen/setting/contact_us_screen.dart';
import '../screen/setting/dynamic_content_screen.dart';
import '../screen/setting/language_screen.dart';
import '../screen/setting/select_protocol_screen.dart';
import '../utils/app_colors.dart';
import '../utils/app_platform.dart';
import 'app_gradient.dart';

class VpnHomeScaffold extends StatefulWidget {
  final Widget body;
  final Widget? bottomNavigationBar;

  static const String fallbackRateUrl =
      'https://play.google.com/store/apps/details?id=com.vpn.puretunnel';

  const VpnHomeScaffold({
    super.key,
    required this.body,
    this.bottomNavigationBar,
  });

  @override
  State<VpnHomeScaffold> createState() => _VpnHomeScaffoldState();
}

class _VpnHomeScaffoldState extends State<VpnHomeScaffold>
    with WidgetsBindingObserver {
  Timer? _heartbeatTimer;
  int _tab = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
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
    }
  }

  void _pingActive() {
    if (Get.isRegistered<VpnSessionRepo>()) {
      Get.find<VpnSessionRepo>().heartbeat();
    }
  }

  void _closeDrawer(BuildContext drawerContext) {
    final scaffold = Scaffold.maybeOf(drawerContext);
    if (scaffold?.isDrawerOpen == true) {
      scaffold!.closeDrawer();
      return;
    }
    Navigator.of(drawerContext).maybePop();
  }

  Future<void> _openRateUs() async {
    if (Get.isRegistered<AppSettingController>()) {
      await Get.find<AppSettingController>().getAppSettingData();
    }
    final prefs = await SharedPreferences.getInstance();
    var url = (prefs.getString('rate_app_url') ?? '').trim();
    if (url.isEmpty) url = VpnHomeScaffold.fallbackRateUrl;
    final uri = Uri.tryParse(url);
    if (uri == null || !(await canLaunchUrl(uri))) {
      AppToast.showToast(
        msg: 'Cannot open rate link'.tr,
        backgroundColor: Colors.red,
      );
      return;
    }
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  Widget _desktopTopBar(BuildContext context) {
    return Container(
      height: 68,
      padding: const EdgeInsets.symmetric(horizontal: 20),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: AppColors.appPrimaryColor.withValues(alpha: 0.16)),
        ),
      ),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: const BorderRadius.all(Radius.circular(8)),
            child: Image.asset(
              'assets/images/iyf-app-logo-mark.png',
              width: 32,
              height: 32,
            ),
          ),
          const SizedBox(width: 10),
          const Text(
            'iyfvpn',
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w800,
              color: Colors.white,
            ),
          ),
          const Spacer(),
          _AppBarRoundButton(
            icon: Icons.language_rounded,
            onPressed: () => Get.to(
              () => const LanguageScreen(),
              transition: Transition.rightToLeft,
            ),
          ),
          const SizedBox(width: 8),
          _AppBarRoundButton(
            icon: Icons.menu_rounded,
            onPressed: () => _showDesktopMenu(context),
          ),
        ],
      ),
    );
  }

  void _showDesktopMenu(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.appBgColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 4, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Menu'.tr,
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: AppColors.appPrimaryColor,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close'.tr,
                    onPressed: () => Navigator.pop(ctx),
                    icon: const Icon(Icons.close_rounded, color: Colors.white, size: 24),
                  ),
                ],
              ),
            ),
            ListTile(
              leading: const Icon(Icons.person_outline),
              title: Text('Profile'.tr),
              onTap: () {
                Navigator.pop(ctx);
                Get.to(() => const ProfileScreen(), transition: Transition.rightToLeft);
              },
            ),
            if (!AppPlatform.isDesktop)
              ListTile(
                leading: const Icon(Icons.wifi_protected_setup_outlined),
                title: Text('Protocols'.tr),
                onTap: () {
                  Navigator.pop(ctx);
                  Get.to(() => SelectProtocolScreen(), transition: Transition.fadeIn);
                },
              ),
            ListTile(
              leading: const Icon(Icons.call),
              title: Text('Contact Us'.tr),
              onTap: () {
                Navigator.pop(ctx);
                Get.to(() => const ContactUsScreen(), transition: Transition.rightToLeft);
              },
            ),
            ListTile(
              leading: const Icon(Icons.policy),
              title: Text('Privacy Policy'.tr),
              onTap: () {
                Navigator.pop(ctx);
                Get.to(
                  () => const DynamicContentScreen(title: 'Privacy Policy', prefKey: 'privacy_policy'),
                  transition: Transition.rightToLeft,
                );
              },
            ),
            ListTile(
              leading: const Icon(Icons.security),
              title: Text('Terms of Service'.tr),
              onTap: () {
                Navigator.pop(ctx);
                Get.to(
                  () => const DynamicContentScreen(title: 'Terms & Conditions', prefKey: 'terms_conditions'),
                  transition: Transition.rightToLeft,
                );
              },
            ),
            ListTile(
              leading: const Icon(Icons.info_outline),
              title: Text('About Us'.tr),
              onTap: () {
                Navigator.pop(ctx);
                Get.to(
                  () => const DynamicContentScreen(title: 'About Us', prefKey: 'about_us'),
                  transition: Transition.rightToLeft,
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
  return Stack(
    children: [
      Positioned.fill(child: AppGradient(deep: _tab == 1)),
      if (AppPlatform.isDesktop)
        Scaffold(
          backgroundColor: Colors.transparent,
          body: Row(
            children: [
              NavigationRail(
                selectedIndex: _tab,
                onDestinationSelected: (value) {
                  setState(() => _tab = value);
                  if (value == 1) VpnLinkController.ensure.refreshIp();
                },
                backgroundColor: const Color(0xE60A1628),
                indicatorColor: AppColors.appPrimaryColor.withValues(alpha: 0.22),
                selectedIconTheme: const IconThemeData(color: AppColors.appPrimaryColor),
                unselectedIconTheme: const IconThemeData(color: Color(0xFFD5E6F2)),
                labelType: NavigationRailLabelType.all,
                destinations: [
                  NavigationRailDestination(
                    icon: const Icon(Icons.home_rounded),
                    label: Text('Home'.tr),
                  ),
                  NavigationRailDestination(
                    icon: const Icon(Icons.public),
                    label: Text('Browser'.tr),
                  ),
                ],
              ),
              const VerticalDivider(width: 1, thickness: 1, color: Color(0x22FFFFFF)),
              Expanded(
                child: Column(
                  children: [
                    _desktopTopBar(context),
                    Expanded(
                      child: IndexedStack(
                        index: _tab,
                        sizing: StackFit.expand,
                        children: [
                          widget.body,
                          const BrowserHomeScreen(embedded: true),
                        ],
                      ),
                    ),
                    if (widget.bottomNavigationBar != null) widget.bottomNavigationBar!,
                  ],
                ),
              ),
            ],
          ),
        )
      else
        Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        centerTitle: true,
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        toolbarHeight: 68,
        leadingWidth: 76,
        leading: Builder(
          builder: (context) => Padding(
            padding: const EdgeInsets.only(left: 16),
            child: _AppBarRoundButton(
              icon: Icons.menu_rounded,
              onPressed: () => Scaffold.of(context).openDrawer(),
            ),
          ),
        ),
        title: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.all(Radius.circular(8)),
              child: Image(
                image: AssetImage('assets/images/iyf-app-logo-mark.png'),
                width: 32,
                height: 32,
                filterQuality: FilterQuality.high,
              ),
            ),
            SizedBox(width: 8),
            Text(
              'iyfvpn',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.2,
                color: Colors.white,
              ),
            ),
          ],
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 16),
            child: _AppBarRoundButton(
              icon: Icons.language_rounded,
              onPressed: () {
                Get.to(
                  () => const LanguageScreen(),
                  transition: Transition.rightToLeft,
                );
              },
            ),
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Container(
            height: 1,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  Colors.transparent,
                  AppColors.appPrimaryColor.withValues(alpha: 0.28),
                  Colors.transparent,
                ],
              ),
            ),
          ),
        ),
      ),
      drawer: Drawer(
        backgroundColor: AppColors.appBgColor,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.zero,
        ),
        child: SafeArea(
          child: Builder(
            builder: (drawerContext) => ListView(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 8, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Menu'.tr,
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                          color: AppColors.appPrimaryColor,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Close'.tr,
                      onPressed: () => _closeDrawer(drawerContext),
                      icon: const Icon(
                        Icons.close_rounded,
                        size: 24,
                        color: Colors.white,
                      ),
                    ),
                  ],
                ),
              ),
              ListTile(
                leading: const Icon(Icons.person_outline),
                title: Text('Profile'.tr),
                onTap: () {
                  _closeDrawer(drawerContext);
                  Get.to(
                    () => const ProfileScreen(),
                    transition: Transition.rightToLeft,
                  );
                },
              ),
              if (!AppPlatform.isDesktop)
                ListTile(
                  leading: const Icon(Icons.wifi_protected_setup_outlined),
                  title: Text('Protocols'.tr),
                  onTap: () {
                    _closeDrawer(drawerContext);
                    Get.to(
                      () => SelectProtocolScreen(),
                      transition: Transition.fadeIn,
                    );
                  },
                ),
              ListTile(
                leading: const Icon(Icons.call),
                title: Text('Contact Us'.tr),
                onTap: () {
                  _closeDrawer(drawerContext);
                  Get.to(
                    () => const ContactUsScreen(),
                    transition: Transition.rightToLeft,
                  );
                },
              ),
              ListTile(
                leading: const Icon(Icons.policy),
                title: Text('Privacy Policy'.tr),
                onTap: () {
                  _closeDrawer(drawerContext);
                  Get.to(
                    () => const DynamicContentScreen(
                      title: 'Privacy Policy',
                      prefKey: 'privacy_policy',
                    ),
                    transition: Transition.rightToLeft,
                  );
                },
              ),
              ListTile(
                leading: const Icon(Icons.security),
                title: Text('Terms of Service'.tr),
                onTap: () {
                  _closeDrawer(drawerContext);
                  Get.to(
                    () => const DynamicContentScreen(
                      title: 'Terms & Conditions',
                      prefKey: 'terms_conditions',
                    ),
                    transition: Transition.rightToLeft,
                  );
                },
              ),
              ListTile(
                leading: const Icon(Icons.info_outline),
                title: Text('About Us'.tr),
                onTap: () {
                  _closeDrawer(drawerContext);
                  Get.to(
                    () => const DynamicContentScreen(
                      title: 'About Us',
                      prefKey: 'about_us',
                    ),
                    transition: Transition.rightToLeft,
                  );
                },
              ),
              ListTile(
                leading: const Icon(Icons.star_outline),
                title: Text('Rate Us'.tr),
                onTap: () {
                  _closeDrawer(drawerContext);
                  _openRateUs();
                },
              ),
            ],
          ),
          ),
        ),
      ),
        body: IndexedStack(
          index: _tab,
          sizing: StackFit.expand,
          children: [
            widget.body,
            const BrowserHomeScreen(embedded: true),
          ],
        ),
        bottomNavigationBar: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.bottomNavigationBar != null) widget.bottomNavigationBar!,
            _HomeBottomNav(
              index: _tab,
              onChanged: (value) {
                setState(() => _tab = value);
                if (value == 1) VpnLinkController.ensure.refreshIp();
              },
            ),
          ],
        ),
        ),
    ],
    );
  }
}

class _HomeBottomNav extends StatelessWidget {
  final int index;
  final ValueChanged<int> onChanged;

  const _HomeBottomNav({
    required this.index,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(
            top: BorderSide(color: AppColors.appPrimaryColor.withValues(alpha: 0.16)),
          ),
        ),
        child: SafeArea(
          top: false,
          child: SizedBox(
            height: 62,
            child: Row(
              children: [
                _item(0, Icons.home_rounded, 'Home'),
                _item(1, Icons.public, 'Browser'),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _item(int value, IconData icon, String label) {
    final selected = index == value;
    final color = selected ? AppColors.appPrimaryColor : const Color(0xFFD5E6F2);
    return Expanded(
      child: InkWell(
        onTap: () => onChanged(value),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: color, size: 24),
            const SizedBox(height: 4),
            Text(
              label.tr,
              style: TextStyle(
                fontSize: 12,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AppBarRoundButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback onPressed;

  const _AppBarRoundButton({
    required this.icon,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Material(
        color: const Color(0xFF0C2C4A),
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onPressed,
          child: SizedBox(
            width: 42,
            height: 42,
            child: Icon(icon, color: AppColors.appPrimaryColor, size: 22),
          ),
        ),
      ),
    );
  }
}
