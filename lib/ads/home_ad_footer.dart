import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:iyfvpn/ads/ads_service.dart';
import 'package:iyfvpn/controller/app_setting_controller.dart';
import 'package:iyfvpn/utils/app_platform.dart';

class HomeAdFooter extends StatelessWidget {
  const HomeAdFooter({super.key});

  @override
  Widget build(BuildContext context) {
    if (AppPlatform.isDesktop) {
      return const SizedBox.shrink();
    }
    if (!Get.isRegistered<AppSettingController>()) {
      return const SizedBox.shrink();
    }

    return GetBuilder<AppSettingController>(
      builder: (settings) {
        if (settings.isPremiumUser) return const SizedBox.shrink();

        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (settings.shouldShowRewarded) const RewardedAdButton(),
            if (settings.shouldShowNative)
              _UnitAdSlot(
                key: ValueKey('native-${settings.admobNativeAd}'),
                adUnitId: settings.admobNativeAd,
                kind: _AdKind.native,
              ),
            if (settings.shouldShowBanner)
              _UnitAdSlot(
                key: ValueKey('banner-${settings.admobBannerAd}'),
                adUnitId: settings.admobBannerAd,
                kind: _AdKind.banner,
              ),
          ],
        );
      },
    );
  }
}

enum _AdKind { banner, native }

class _UnitAdSlot extends StatefulWidget {
  final String adUnitId;
  final _AdKind kind;

  const _UnitAdSlot({super.key, required this.adUnitId, required this.kind});

  @override
  State<_UnitAdSlot> createState() => _UnitAdSlotState();
}

class _UnitAdSlotState extends State<_UnitAdSlot> {
  BannerAd? _banner;
  NativeAd? _native;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant _UnitAdSlot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.adUnitId != widget.adUnitId || oldWidget.kind != widget.kind) {
      _disposeAds();
      _loaded = false;
      _load();
    }
  }

  void _load() {
    if (widget.adUnitId.isEmpty) return;
    if (widget.kind == _AdKind.banner) {
      final banner = BannerAd(
        adUnitId: widget.adUnitId,
        size: AdSize.banner,
        request: const AdRequest(),
        listener: BannerAdListener(
          onAdLoaded: (ad) {
            if (!mounted) return;
            setState(() => _loaded = true);
          },
          onAdFailedToLoad: (ad, error) {
            ad.dispose();
            if (!mounted) return;
            setState(() => _loaded = false);
          },
        ),
      );
      _banner = banner;
      banner.load();
      return;
    }

    final native = NativeAd(
      adUnitId: widget.adUnitId,
      request: const AdRequest(),
      nativeTemplateStyle: NativeTemplateStyle(
        templateType: TemplateType.small,
        mainBackgroundColor: Colors.transparent,
        cornerRadius: 12,
      ),
      listener: NativeAdListener(
        onAdLoaded: (ad) {
          if (!mounted) return;
          setState(() => _loaded = true);
        },
        onAdFailedToLoad: (ad, error) {
          ad.dispose();
          if (!mounted) return;
          setState(() => _loaded = false);
        },
      ),
    );
    _native = native;
    native.load();
  }

  void _disposeAds() {
    _banner?.dispose();
    _native?.dispose();
    _banner = null;
    _native = null;
  }

  @override
  void dispose() {
    _disposeAds();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_loaded) return const SizedBox.shrink();
    if (widget.kind == _AdKind.banner && _banner != null) {
      return SizedBox(
        width: _banner!.size.width.toDouble(),
        height: _banner!.size.height.toDouble(),
        child: AdWidget(ad: _banner!),
      );
    }
    if (_native != null) {
      return SizedBox(
        height: 100,
        width: double.infinity,
        child: AdWidget(ad: _native!),
      );
    }
    return const SizedBox.shrink();
  }
}

class RewardedAdButton extends StatefulWidget {
  const RewardedAdButton({super.key});

  @override
  State<RewardedAdButton> createState() => _RewardedAdButtonState();
}

class _RewardedAdButtonState extends State<RewardedAdButton> {
  @override
  void initState() {
    super.initState();
    RewardedAdManager.instance.preload();
  }

  @override
  Widget build(BuildContext context) {
    return TextButton(
      onPressed: RewardedAdManager.instance.show,
      child: Text('Watch ad'.tr),
    );
  }
}

class RewardedAdManager {
  RewardedAdManager._();
  static final RewardedAdManager instance = RewardedAdManager._();

  RewardedAd? _ad;
  bool _loading = false;

  void preload() {
    final unitId = AdHelper.rewardedAdUnitId;
    if (unitId.isEmpty || _ad != null) return;
    _load(unitId);
  }

  void show() {
    final unitId = AdHelper.rewardedAdUnitId;
    if (unitId.isEmpty) return;
    final ready = _ad;
    if (ready == null) {
      _load(unitId, showWhenLoaded: true);
      return;
    }
    ready.show(onUserEarnedReward: (ad, reward) {});
    _ad = null;
    _load(unitId);
  }

  void _load(String unitId, {bool showWhenLoaded = false}) {
    if (_loading) return;
    _loading = true;
    RewardedAd.load(
      adUnitId: unitId,
      request: const AdRequest(),
      rewardedAdLoadCallback: RewardedAdLoadCallback(
        onAdLoaded: (ad) {
          _loading = false;
          _ad = ad;
          ad.fullScreenContentCallback = FullScreenContentCallback(
            onAdDismissedFullScreenContent: (ad) {
              ad.dispose();
              if (identical(_ad, ad)) _ad = null;
              _load(unitId);
            },
            onAdFailedToShowFullScreenContent: (ad, error) {
              ad.dispose();
              if (identical(_ad, ad)) _ad = null;
            },
          );
          if (showWhenLoaded) show();
        },
        onAdFailedToLoad: (error) {
          _loading = false;
        },
      ),
    );
  }
}

class AppOpenAdManager {
  AppOpenAdManager._();
  static final AppOpenAdManager instance = AppOpenAdManager._();

  AppOpenAd? _ad;
  bool _loading = false;
  bool _showing = false;
  bool _sawBackground = false;

  void preload() => _load();

  void onBackground() {
    _sawBackground = true;
    _load();
  }

  void onForeground() {
    if (!_sawBackground || _showing) return;
    final ad = _ad;
    if (ad == null) {
      _load();
      return;
    }
    _showing = true;
    ad.show();
  }

  void _load() {
    if (_loading || _ad != null) return;
    if (!Get.isRegistered<AppSettingController>()) return;
    final settings = Get.find<AppSettingController>();
    if (!settings.shouldShowOpen) return;
    final unitId = settings.admobOpenAd;
    if (unitId.isEmpty) return;
    _loading = true;
    AppOpenAd.load(
      adUnitId: unitId,
      request: const AdRequest(),
      adLoadCallback: AppOpenAdLoadCallback(
        onAdLoaded: (ad) {
          _loading = false;
          _ad = ad;
          ad.fullScreenContentCallback = FullScreenContentCallback(
            onAdDismissedFullScreenContent: (ad) {
              _showing = false;
              ad.dispose();
              _ad = null;
              _load();
            },
            onAdFailedToShowFullScreenContent: (ad, error) {
              _showing = false;
              ad.dispose();
              _ad = null;
            },
          );
        },
        onAdFailedToLoad: (error) {
          _loading = false;
        },
      ),
    );
  }
}
