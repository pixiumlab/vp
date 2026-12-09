import 'dart:async';
import 'dart:convert';
import 'dart:developer';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../controller/app_setting_controller.dart';
import '../../controller/auth_controller.dart';
import '../../controller/general_setting_controller.dart';
import '../../controller/profile_controller.dart';
import '../../controller/subscription_controller.dart';
import '../../utils/app_colors.dart';
import '../../utils/app_strings.dart';
import '../../utils/app_platform.dart';
import '../../utils/desktop_navigation.dart';
import '../../utils/premium_access.dart';
import '../auth/signin_screen.dart';
import '../home/open_vpn_home_screen.dart';
import '../home/v2_home_screen.dart';
import '../home/wg_home_screen.dart';
import '../profile/profile_screen.dart';
import 'mobile_pay_screen.dart';

class InAppPurchaseScreen extends StatefulWidget {
  const InAppPurchaseScreen({super.key});

  @override
  State<InAppPurchaseScreen> createState() => _InAppPurchaseScreenState();
}

class _InAppPurchaseScreenState extends State<InAppPurchaseScreen> {
  // ── IAP ─────────────────────────────────────────────────────────────────────
  final InAppPurchase _iap = InAppPurchase.instance;
  StreamSubscription<List<PurchaseDetails>>? _purchaseSub;

  List<ProductDetails> _products = [];
  List<Map<String, dynamic>> _webPlans = [];
  List<Map<String, dynamic>> _methods = [];
  String _websiteUrl = '';
  String _loginUrl = '';
  String? _methodId;
  int? _webPlanId;
  bool _isLoading = true;
  bool _isPurchasing = false;
  bool _alreadyPurchased = false;

  // Avoid duplicate backend activation calls from repeated purchase stream events.
  final Set<String> _processedPurchaseKeys = <String>{};
  bool _restoreRequested = false;

  // ── Product IDs ──────────────────────────────────────────────────────────────
  final Set<String> _productIds = {'one_month', 'six_month', 'twelve_month'};

  // ────────────────────────────────────────────────────────────────────────────
  @override
  void initState() {
    super.initState();
    _initializeIAP();
  }

  @override
  void dispose() {
    _purchaseSub?.cancel();
    super.dispose();
  }

  // ══════════════════════════════════════════════════════════════════════════════
  // INITIALISATION
  // ══════════════════════════════════════════════════════════════════════════════

  Future<void> _initializeIAP() async {
    await _loadWebsitePayments();
    final available = await _iap.isAvailable();
    if (!available) {
      if (mounted) setState(() => _isLoading = false);
      return;
    }

    _purchaseSub = _iap.purchaseStream.listen(
      _onPurchaseUpdate,
      onDone: () => _purchaseSub?.cancel(),
      onError: (e) {
        log('Purchase stream error: $e');
        if (mounted) setState(() => _isPurchasing = false);
        _snack('Error'.tr, 'Purchase stream error'.tr, Colors.red);
      },
    );

    await _syncPurchaseStateFromServer();
    await _restorePurchases();
    await _fetchProducts();
  }

  // ══════════════════════════════════════════════════════════════════════════════
  // PURCHASE STATE (local cache – source of truth is Google Play)
  // ══════════════════════════════════════════════════════════════════════════════

  Future<void> _syncPurchaseStateFromServer() async {
    _alreadyPurchased = await PremiumAccess.isLocallyPremium();

    if (Get.isRegistered<ProfileController>()) {
      final profileController = Get.find<ProfileController>();
      await profileController.getProfileData();
      final data = profileController.profileData;
      _alreadyPurchased = _flag(data?['play_active']);
      final hasAccess = profileController.isPremiumActive(data);
      if (hasAccess) {
        await PremiumAccess.grant();
      } else {
        await PremiumAccess.revoke(markCancelled: false);
      }
      if (Get.isRegistered<AppSettingController>()) {
        Get.find<AppSettingController>().applyLocalPremium(hasAccess);
      }
      if (mounted) setState(() {});
      return;
    }

    if (_alreadyPurchased) {
      await PremiumAccess.grant();
    } else {
      await PremiumAccess.revoke(markCancelled: false);
    }

    if (Get.isRegistered<AppSettingController>()) {
      Get.find<AppSettingController>().applyLocalPremium(_alreadyPurchased);
    }
    if (mounted) setState(() {});
  }

  Future<void> _savePurchaseComplete() async {
    await PremiumAccess.grant();
    if (mounted) setState(() => _alreadyPurchased = true);

    if (Get.isRegistered<AppSettingController>()) {
      Get.find<AppSettingController>().applyLocalPremium(true);
      await Get.find<AppSettingController>().updatePremiumStatus();
    }
    if (Get.isRegistered<ProfileController>()) {
      await Get.find<ProfileController>().getProfileData();
    }
  }

  // ══════════════════════════════════════════════════════════════════════════════
  // PRODUCT FETCHING
  // ══════════════════════════════════════════════════════════════════════════════

  Future<void> _restorePurchases() async {
    try {
      await _iap.restorePurchases();
    } catch (e) {
      log('Restore error: $e');
    }
  }

  Future<void> _onRestoreTapped() async {
    if (_isPurchasing) return;
    if (mounted) setState(() => _isPurchasing = true);
    _restoreRequested = true;
    try {
      await _iap.restorePurchases();
      await Future.delayed(const Duration(seconds: 2));
      if (mounted && !_alreadyPurchased) {
        _snack('No purchases'.tr, 'No active subscription found to restore'.tr, Colors.orange);
      }
    } catch (e) {
      log('Restore tap error: $e');
      _snack('Error'.tr, 'Could not restore purchases'.tr, Colors.red);
    } finally {
      _restoreRequested = false;
      if (mounted) setState(() => _isPurchasing = false);
    }
  }

  Future<void> _loadWebsitePayments() async {
    try {
      final response = await http
          .get(Uri.parse('${AppStrings.baseUrl}/api/mobile-payment'))
          .timeout(const Duration(seconds: 20));
      if (response.statusCode != 200) return;
      final data = jsonDecode(response.body);
      if (data is! Map) return;
      final plans = (data['plans'] as List? ?? [])
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList();
      final methods = (data['methods'] as List? ?? [])
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList();
      if (!mounted) return;
      setState(() {
        _webPlans = plans;
        _methods = methods;
        _websiteUrl = (data['website_url'] ?? '').toString();
        _loginUrl = (data['login_url'] ?? '').toString();
        if (plans.isNotEmpty && _webPlanId == null) {
          final rawId = plans.first['id'];
          _webPlanId = rawId is int ? rawId : int.tryParse('$rawId');
        }
        if (_methodId == null && methods.isNotEmpty) {
          final ready = methods.cast<Map<String, dynamic>>().where((item) => item['ready'] == true);
          _methodId = (ready.isEmpty ? methods.first : ready.first)['id']?.toString();
        }
      });
    } catch (e) {
      log('Website payment catalog error: $e');
    }
  }

  String _phoneUrl(String raw) {
    if (raw.isEmpty || !kDebugMode) return raw;
    final target = Uri.parse(AppStrings.baseUrl);
    final uri = Uri.tryParse(raw);
    if (uri == null || !uri.hasScheme) return raw;
    return uri.replace(
      scheme: target.scheme,
      host: target.host,
      port: target.hasPort ? target.port : 0,
    ).toString();
  }

  Future<void> _payOnDevice() async {
    final shown = _methods.isEmpty
        ? [
            {'id': 'usd2usd', 'name': 'USDT', 'ready': true},
            {'id': 'bepusdt', 'name': 'USDT Pay', 'ready': true},
            {'id': 'alipay', 'name': 'Alipay', 'ready': true},
          ]
        : _methods;
    final selectedId = _methodId ?? shown.first['id']?.toString();
    final method = shown.cast<Map<String, dynamic>>().firstWhere(
          (item) => item['id']?.toString() == selectedId,
          orElse: () => shown.first,
        );
    if (method['ready'] != true) {
      _snack('Payment'.tr, 'This payment method is not available yet'.tr, Colors.orange);
      return;
    }
    if (_webPlanId == null) {
      _snack('Payment'.tr, 'Choose a plan'.tr, Colors.orange);
      return;
    }

    String token = '';
    if (Get.isRegistered<AuthController>()) {
      token = await Get.find<AuthController>().getAuthToken();
    }

    String url = _phoneUrl(_loginUrl.isNotEmpty ? _loginUrl : _websiteUrl);
    if (token.isNotEmpty) {
      try {
        final response = await http
            .post(
              Uri.parse('${AppStrings.baseUrl}/api/user/mobile-pay'),
              headers: {
                'Accept': 'application/json',
                'Content-Type': 'application/json',
                'Authorization': 'Bearer $token',
              },
              body: jsonEncode({
                'plan_id': _webPlanId,
                'gateway': selectedId,
              }),
            )
            .timeout(const Duration(seconds: 30));
        final data = jsonDecode(response.body);
        final payUrl = data is Map ? data['url']?.toString() ?? '' : '';
        if (response.statusCode == 200 && payUrl.isNotEmpty) {
          url = _phoneUrl(payUrl);
        } else {
          final message = data is Map ? (data['message'] ?? data['error'] ?? '').toString() : '';
          _snack('Payment'.tr, message.isEmpty ? 'Could not start the payment'.tr : message, Colors.red);
          return;
        }
      } catch (e) {
        log('Mobile pay error: $e');
        _snack('Payment'.tr, 'Could not start the payment'.tr, Colors.red);
        return;
      }
    }

    if (url.isEmpty) {
      _snack('Payment'.tr, 'The official website is not set'.tr, Colors.orange);
      return;
    }

    final paid = await Get.to<bool>(() => MobilePayScreen(url: url));
    if (paid == true && Get.isRegistered<ProfileController>()) {
      await Get.find<ProfileController>().getProfileData();
      if (mounted) setState(() {});
    }
  }

  Future<void> _fetchProducts() async {
    try {
      final response = await _iap.queryProductDetails(_productIds);
      log('Products found: ${response.productDetails.length}');
      log('Not found IDs: ${response.notFoundIDs}');

      // Deduplicate by product ID – keep the first occurrence
      final Map<String, ProductDetails> unique = {};
      for (final p in response.productDetails) {
        unique.putIfAbsent(p.id, () => p);
      }

      final deduped = unique.values.toList();

      if (mounted) {
        setState(() {
          _products = deduped;
          _isLoading = false;
        });
      }

      if (response.notFoundIDs.isNotEmpty) {
        _snack('Warning'.tr, 'Some products unavailable'.tr, Colors.orange);
      }
      if (deduped.isEmpty) {
        _snack('Error'.tr, 'No products available'.tr, Colors.red);
      }
    } catch (e) {
      log('Product fetch error: $e');
      if (mounted) setState(() => _isLoading = false);
      _snack('Error'.tr, 'Failed to load products'.tr, Colors.red);
    }
  }

  Future<void> _startPurchase(ProductDetails product) async {
    if (_isPurchasing) {
      _snack('Info'.tr, 'Purchase already in progress'.tr, Colors.orange);
      return;
    }

    if (_alreadyPurchased) {
      Get.offAll(() => const ProfileScreen(), transition: Transition.fadeIn);
      return;
    }

    String token = '';
    if (Get.isRegistered<AuthController>()) {
      token = await Get.find<AuthController>().getAuthToken();
    }
    if (token.isEmpty) {
      _snack('Login required'.tr, 'Sign in before purchasing a plan'.tr, Colors.orange);
      Get.to(() => const SignInScreen(), transition: Transition.fadeIn);
      return;
    }

    await _executePurchase(product);
  }

  Future<void> _executePurchase(ProductDetails product) async {
    try {
      if (mounted) setState(() => _isPurchasing = true);

      final param = PurchaseParam(productDetails: product);
      final ok = await _iap.buyNonConsumable(purchaseParam: param);

      if (!ok) {
        if (mounted) setState(() => _isPurchasing = false);
        _snack('Error'.tr, 'Failed to start purchase'.tr, Colors.red);
      }
      // On success the purchase stream fires; handled in _onPurchaseUpdate.
    } catch (e) {
      log('executePurchase error: $e');
      if (mounted) setState(() => _isPurchasing = false);
      _snack('Error'.tr, e.toString(), Colors.red);
    }
  }

  // ══════════════════════════════════════════════════════════════════════════════
  // PURCHASE STREAM HANDLER
  // ══════════════════════════════════════════════════════════════════════════════

  Future<void> _onPurchaseUpdate(List<PurchaseDetails> purchases) async {
    for (final purchase in purchases) {
      switch (purchase.status) {
        // ── Pending ────────────────────────────────────────────────────────────
        case PurchaseStatus.pending:
          if (mounted) setState(() => _isPurchasing = true);
          log('Pending: ${purchase.productID}');
          // Do NOT complete a pending purchase – wait for the next status event.
          break;

        // ── Error ──────────────────────────────────────────────────────────────
        case PurchaseStatus.error:
          if (mounted) setState(() => _isPurchasing = false);
          log('Purchase error: ${purchase.error}');
          _snack('Error'.tr, purchase.error?.message ?? 'Purchase failed'.tr, Colors.red);
          await _safeComplete(purchase);
          break;

        // ── Cancelled ─────────────────────────────────────────────────────────
        case PurchaseStatus.canceled:
          if (mounted) setState(() => _isPurchasing = false);
          log('Cancelled: ${purchase.productID}');
          _snack('Cancelled'.tr, 'Purchase was cancelled'.tr, Colors.orange);
          await _safeComplete(purchase);
          break;

        case PurchaseStatus.purchased:
        case PurchaseStatus.restored:
          log('${purchase.status}: ${purchase.productID}');

          final purchaseKey = '${purchase.productID}_${purchase.purchaseID ?? purchase.verificationData.serverVerificationData}';
          if (_processedPurchaseKeys.contains(purchaseKey)) {
            await _safeComplete(purchase);
            continue;
          }

          final shouldActivate = purchase.status == PurchaseStatus.purchased || _restoreRequested;

          if (!shouldActivate) {
            await _safeComplete(purchase);
            continue;
          }

          _processedPurchaseKeys.add(purchaseKey);
          await _handleActivation(purchase);
          break;
      }
    }
  }

  // ══════════════════════════════════════════════════════════════════════════════
  // SUBSCRIPTION ACTIVATION (acknowledge + backend sync)
  // ══════════════════════════════════════════════════════════════════════════════

  Future<void> _handleActivation(PurchaseDetails purchase) async {
    try {
      final planValidity = _validityDays(purchase.productID);
      if (planValidity <= 0) {
        if (mounted) setState(() => _isPurchasing = false);
        _snack('Error'.tr, 'Unknown subscription plan'.tr, Colors.red);
        await _safeComplete(purchase);
        return;
      }

      // ① Acknowledge / complete the purchase with Google Play FIRST.
      //    Google Play will automatically refund if not acknowledged within 3 days.
      await _safeComplete(purchase);

      // ② Find local product details for price / title
      ProductDetails? product;
      try {
        product = _products.firstWhere((p) => p.id == purchase.productID);
      } catch (_) {
        log('Product not in local list: ${purchase.productID}');
      }

      final priceValue = product != null ? _priceValue(product) : '0';
      final packageName = product != null ? _planName(product.id) : _planName(purchase.productID);

      // ③ Sync with your backend
      final statusCode = await Get.find<SubscriptionController>().purchaseSubscription(
        packageName: packageName.toString(),
        validity: '$planValidity',
        price: priceValue.toString(),
        productId: purchase.productID,
      );

      if (mounted) setState(() => _isPurchasing = false);

      if (statusCode == 200) {
        await _savePurchaseComplete();
        _snack('Success'.tr, 'Subscription activated!'.tr, Colors.green);
        await Future.delayed(const Duration(seconds: 1));
        if (mounted) {
          Get.offAll(() => const ProfileScreen(), transition: Transition.fadeIn);
        }
      } else {
        _snack('Warning'.tr, 'Purchase done but activation failed. Try restore.'.tr, Colors.orange);
      }
    } catch (e) {
      log('handleActivation error: $e');
      if (mounted) setState(() => _isPurchasing = false);
      _snack('Warning'.tr, 'Purchase ok but sync failed. Try restore.'.tr, Colors.orange);
      // Still try to complete so Google Play does not refund
      await _safeComplete(purchase);
    }
  }

  /// Safely acknowledges a purchase with Google Play.
  Future<void> _safeComplete(PurchaseDetails purchase) async {
    if (purchase.pendingCompletePurchase) {
      try {
        await _iap.completePurchase(purchase);
      } catch (e) {
        log('completePurchase error: $e');
      }
    }
  }

  // ══════════════════════════════════════════════════════════════════════════════
  // HELPERS
  // ══════════════════════════════════════════════════════════════════════════════

  bool _flag(dynamic value) {
    return value == 1 || value == '1' || value == true;
  }

  int _validityDays(String id) {
    switch (id) {
      case 'one_month':
        return 30;
      case 'six_month':
        return 180;
      case 'twelve_month':
        return 365;
      default:
        return 0;
    }
  }

  String _planName(String id) {
    switch (id) {
      case 'one_month':
        return 'Monthly Plan'.tr;
      case 'six_month':
        return '6 Months Plan'.tr;
      case 'twelve_month':
        return '12 Months Plan'.tr;
      default:
        return 'Premium Plan'.tr;
    }
  }

  String _validityLabel(String id) {
    switch (id) {
      case 'one_month':
        return '30 days access'.tr;
      case 'six_month':
        return '180 days access'.tr;
      case 'twelve_month':
        return '365 days access'.tr;
      default:
        return 'Premium access'.tr;
    }
  }

  String _displayPrice(ProductDetails product) {
    final p = product.price.trim();
    if (p.isEmpty || p.toLowerCase() == 'free') return product.rawPrice.toString();
    return p;
  }

  String _priceValue(ProductDetails product) {
    final fromLabel = _displayPrice(product).replaceAll(RegExp(r'[^\d.]'), '');
    if (fromLabel.isNotEmpty) return fromLabel;
    return product.rawPrice.toString();
  }

  void _snack(String title, String msg, Color bg) {
    Get.snackbar(
      title,
      msg,
      snackPosition: SnackPosition.BOTTOM,
      duration: const Duration(seconds: 2),
      backgroundColor: bg,
      margin: const EdgeInsets.only(bottom: 8, left: 16, right: 16),
      colorText: Colors.white,
      isDismissible: true,
      snackStyle: SnackStyle.FLOATING,
    );
  }

  // ── Navigation ────────────────────────────────────────────────────────────────
  Future<void> _navigateHome() async {
    if (AppPlatform.isDesktop) {
      await navigateToVpnHome(replaceAll: true);
      return;
    }
    final prefs = await SharedPreferences.getInstance();
    final proto = prefs.getString('selected_vpn_protocol') ?? '';
    final general = Get.find<GeneralSettingController>().appGeneralData;
    final def = (general?['default_protocol'] ?? 'v2ray').toString().toLowerCase();

    final resolved = (proto.isEmpty || proto == 'automatic') ? def : proto.toLowerCase();

    switch (resolved) {
      case 'openvpn':
        Get.offAll(() => const OpenVpnHomeScreen(), transition: Transition.leftToRight);
        break;
      case 'wireguard':
        Get.offAll(() => const WGHomeScreen(), transition: Transition.leftToRight);
        break;
      default:
        Get.offAll(() => const V2HomeScreen(), transition: Transition.leftToRight);
    }
  }

  // ══════════════════════════════════════════════════════════════════════════════
  // UI
  // ══════════════════════════════════════════════════════════════════════════════

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (!didPop) await _navigateHome();
      },
      child: Scaffold(
        backgroundColor: AppColors.appBgColor,
        appBar: AppBar(
          centerTitle: true,
          backgroundColor: AppColors.appBgColor,
          elevation: 0,
          leading: IconButton(
            onPressed: _navigateHome,
            icon: const Icon(Icons.arrow_back_ios_new_rounded, color: Colors.white, size: 20),
          ),
          title: Text(
            'Purchase Subscription'.tr,
            style: GoogleFonts.inter(
              fontSize: 18,
              fontWeight: FontWeight.w600,
              color: Colors.white,
            ),
          ),
        ),
        body: Stack(
          children: [
            SafeArea(child: _buildBody()),
            if (_isPurchasing) _buildPurchasingOverlay(),
          ],
        ),
      ),
    );
  }

  Widget _buildBody() {
    if (_isLoading) {
      return const Center(
        child: CircularProgressIndicator(
          color: AppColors.appPrimaryColor,
          strokeWidth: 2.5,
        ),
      );
    }

    final showWebsitePay = Platform.isAndroid || AppPlatform.isDesktop;
    final showPlayBilling =
        (!Platform.isAndroid && !AppPlatform.isDesktop) || _products.isNotEmpty;

    return Column(
      children: [
        Expanded(
          child: SingleChildScrollView(
            physics: const BouncingScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_alreadyPurchased) _buildPurchasedBanner(),
                if (_alreadyPurchased) const SizedBox(height: 16),
                if (showWebsitePay) _buildWebsitePaymentsContent(),
                if (showPlayBilling) ...[
                  if (showWebsitePay) const SizedBox(height: 20),
                  _buildPlayBillingSection(),
                ],
              ],
            ),
          ),
        ),
        if (showWebsitePay) _buildPayNowBar(),
      ],
    );
  }

  BoxDecoration _primarySectionDecoration({bool selected = false}) {
    return BoxDecoration(
      color: AppColors.appPrimaryColor.withValues(alpha: selected ? 0.14 : 0.08),
      borderRadius: BorderRadius.circular(16),
      border: Border.all(
        color: AppColors.appPrimaryColor.withValues(alpha: selected ? 0.65 : 0.35),
        width: selected ? 1.5 : 1,
      ),
    );
  }

  Widget _sectionTitle(String title, {String? subtitle}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: GoogleFonts.inter(
              fontSize: 17,
              fontWeight: FontWeight.w700,
              color: Colors.white,
            ),
          ),
          if (subtitle != null && subtitle.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              subtitle,
              style: GoogleFonts.inter(
                fontSize: 12,
                color: const Color(0xFF94A3B8),
                height: 1.35,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildPlayBillingSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: _primarySectionDecoration(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _sectionTitle('Choose Your Plan'.tr),
              ListView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: _products.length,
                itemBuilder: (_, i) {
                  final p = _products[i];
                  final badge = i == 1 ? 'Popular'.tr : i == 2 ? 'Best Value'.tr : null;
                  final recommended = i == 1;
                  return _buildPlanCard(
                    product: p,
                    badgeText: badge,
                    isRecommended: recommended,
                  );
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Center(
          child: TextButton(
            onPressed: _isPurchasing ? null : _onRestoreTapped,
            child: Text(
              'Restore purchases'.tr,
              style: GoogleFonts.inter(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: AppColors.appPrimaryColor,
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            'Payment is charged through Google Play at purchase. Subscriptions auto-renew unless cancelled at least 24 hours before the end of the current period. Manage or cancel anytime in Google Play.'.tr,
            textAlign: TextAlign.center,
            style: GoogleFonts.inter(
              fontSize: 11,
              color: const Color(0xFF64748B),
              height: 1.45,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildPayNowBar() {
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
        decoration: BoxDecoration(
          color: AppColors.appBgColor,
          border: Border(
            top: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
          ),
        ),
        child: SizedBox(
          width: double.infinity,
          height: 52,
          child: ElevatedButton(
            onPressed: _isPurchasing ? null : _payOnDevice,
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.appPrimaryColor,
              foregroundColor: AppColors.appOnPrimaryColor,
              elevation: 0,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            ),
            child: Text(
              'Pay Now'.tr,
              style: GoogleFonts.inter(fontSize: 16, fontWeight: FontWeight.w700),
            ),
          ),
        ),
      ),
    );
  }

  // ── Status banner ─────────────────────────────────────────────────────────────

  Widget _buildWebsitePaymentsContent() {
    final methods = _methods.isEmpty
        ? [
            {'id': 'usd2usd', 'name': 'USDT', 'detail': 'TRC20', 'ready': true},
            {'id': 'bepusdt', 'name': 'USDT Pay', 'detail': 'CSCS', 'ready': true},
            {'id': 'alipay', 'name': 'Alipay', 'detail': 'CNY', 'ready': true},
          ]
        : _methods;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: _primarySectionDecoration(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _sectionTitle(
                'Choose method'.tr,
                subtitle: 'Sign in on the official website, then finish payment here.'.tr,
              ),
              ...methods.map((method) {
                final id = method['id'].toString();
                final selected = _methodId == id;
                final ready = method['ready'] == true;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: ready ? () => setState(() => _methodId = id) : null,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                        decoration: _primarySectionDecoration(selected: selected),
                        child: Row(
                          children: [
                            Icon(
                              id == 'alipay'
                                  ? Icons.account_balance_wallet_outlined
                                  : Icons.currency_exchange,
                              color: ready ? AppColors.appPrimaryColor : const Color(0xFF64748B),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    method['name'].toString(),
                                    style: GoogleFonts.inter(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w600,
                                      color: Colors.white,
                                    ),
                                  ),
                                  Text(
                                    ready ? method['detail'].toString() : 'Not available yet'.tr,
                                    style: GoogleFonts.inter(
                                      fontSize: 12,
                                      color: const Color(0xFF94A3B8),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Icon(
                              selected ? Icons.radio_button_checked : Icons.radio_button_off,
                              color: selected ? AppColors.appPrimaryColor : const Color(0xFF64748B),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              }),
            ],
          ),
        ),
        if (_webPlans.isNotEmpty) ...[
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: _primarySectionDecoration(),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _sectionTitle('Choose plan'.tr),
                ..._webPlans.map((plan) {
                  final id = plan['id'];
                  final selected = _webPlanId == id;
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => setState(() => _webPlanId = id is int ? id : int.tryParse('$id')),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                        decoration: _primarySectionDecoration(selected: selected),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                '${plan['name']} · ${plan['validity']} ${'days'.tr}',
                                style: GoogleFonts.inter(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                            Text(
                              '\$${plan['price']}',
                              style: GoogleFonts.inter(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                                color: AppColors.appPrimaryColor,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Icon(
                              selected ? Icons.radio_button_checked : Icons.radio_button_off,
                              color: selected ? AppColors.appPrimaryColor : const Color(0xFF64748B),
                              size: 22,
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                }),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildPurchasedBanner() => Container(
        margin: const EdgeInsets.fromLTRB(24, 8, 24, 0),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: AppColors.appPrimaryColor.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.appPrimaryColor.withValues(alpha: 0.4)),
        ),
        child: Row(
          children: [
            Icon(Icons.verified_rounded, color: AppColors.appPrimaryColor, size: 22),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'You already have an active subscription.'.tr,
                style: GoogleFonts.inter(
                  fontSize: 13,
                  color: AppColors.appPrimaryColor,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
      );

  // ── Plan card ─────────────────────────────────────────────────────────────────

  Widget _buildPlanCard({
    required ProductDetails product,
    String? badgeText,
    bool isRecommended = false,
  }) {
    final String buttonLabel =
        _alreadyPurchased ? 'Active ✓'.tr : 'Subscribe'.tr;

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: isRecommended
              ? [
                  AppColors.appPrimaryColor.withValues(alpha: 0.07),
                  AppColors.appPrimaryColor.withValues(alpha: 0.02),
                ]
              : [
                  AppColors.appPrimaryColor.withValues(alpha: 0.04),
                  Colors.white,
                ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: isRecommended
              ? AppColors.appPrimaryColor.withValues(alpha: 0.5)
              : AppColors.appPrimaryColor.withValues(alpha: 0.2),
          width: isRecommended ? 2 : 1,
        ),
        boxShadow: [
          BoxShadow(
            color: isRecommended
                ? AppColors.appPrimaryColor.withValues(alpha: 0.12)
                : Colors.black.withValues(alpha: 0.04),
            blurRadius: isRecommended ? 14 : 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Stack(
        children: [
          Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: () => _startPurchase(product),
              borderRadius: BorderRadius.circular(20),
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // ── Icon + plan name ──────────────────────────────────────
                    Row(
                      children: [
                        Container(
                          width: 56,
                          height: 56,
                          decoration: BoxDecoration(
                            color: AppColors.appPrimaryColor.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: const Icon(
                            Icons.workspace_premium_rounded,
                            color: AppColors.appPrimaryColor,
                            size: 28,
                          ),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _planName(product.id),
                                style: GoogleFonts.inter(
                                  color: Colors.white,
                                  fontSize: 20,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                _validityLabel(product.id),
                                style: GoogleFonts.inter(
                                  color: const Color(0xFF64748B),
                                  fontSize: 14,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),

                    const SizedBox(height: 16),

                    // ── Price + CTA ───────────────────────────────────────────
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              _displayPrice(product),
                              style: GoogleFonts.inter(
                                color: AppColors.appPrimaryColor,
                                fontSize: 28,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'per period'.tr,
                              style: GoogleFonts.inter(
                                color: const Color(0xFF94A3B8),
                                fontSize: 12,
                              ),
                            ),
                            const SizedBox(height: 10),
                            // CTA button
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 16, vertical: 10),
                              decoration: BoxDecoration(
                                color: _alreadyPurchased
                                    ? Colors.grey
                                    : AppColors.appPrimaryColor,
                                borderRadius: BorderRadius.circular(20),
                                boxShadow: _alreadyPurchased
                                    ? []
                                    : [
                                        BoxShadow(
                                          color: AppColors.appPrimaryColor
                                              .withValues(alpha: 0.35),
                                          blurRadius: 8,
                                          offset: const Offset(0, 3),
                                        ),
                                      ],
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    buttonLabel,
                                    style: GoogleFonts.inter(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color: Colors.white,
                                    ),
                                  ),
                                  if (!_alreadyPurchased) ...[
                                    const SizedBox(width: 6),
                                    const Icon(
                                      Icons.arrow_forward_rounded,
                                      color: Colors.white,
                                      size: 16,
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),

          // ── Top-right badge (Popular / Best Value) ─────────────────────────
          if (badgeText != null)
            Positioned(
              top: 0,
              right: 0,
              child: Container(
                decoration: BoxDecoration(
                  color: AppColors.appPrimaryColor,
                  borderRadius: const BorderRadius.only(
                    topRight: Radius.circular(20),
                    bottomLeft: Radius.circular(12),
                  ),
                ),
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                child: Text(
                  badgeText,
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  // ── Processing overlay ────────────────────────────────────────────────────────

  Widget _buildPurchasingOverlay() => Container(
        color: Colors.black.withValues(alpha: 0.5),
        child: Center(
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 40),
            padding: const EdgeInsets.all(32),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const CircularProgressIndicator(
                  color: AppColors.appPrimaryColor,
                  strokeWidth: 3,
                ),
                const SizedBox(height: 20),
                Text(
                  'Processing...'.tr,
                  style: GoogleFonts.inter(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Please wait while we process\nyour purchase',
                  textAlign: TextAlign.center,
                  style: GoogleFonts.inter(
                    color: const Color(0xFF64748B),
                    fontSize: 14,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
}

