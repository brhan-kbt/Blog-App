import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'dart:io' show Platform;
import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import '../state/blog_store.dart';

import '../config/ad_config.dart';
import '../consent/consent_service.dart';
import '../services/reward_service.dart';

class AdService {
  static final AdService instance = AdService._internal();
  AdService._internal();
  
  bool get policy {
    try {
      if (Get.isRegistered<BlogStore>()) {
        return Get.find<BlogStore>().adpExist.value;
      }
      return false;
    } catch (_) {
      return false;
    }
  }

  InterstitialAd? _interstitialAd;
  RewardedAd? _rewardedAd;
  RewardedInterstitialAd? _rewardedInterstitialAd;

  /// Call once ConsentService is ready. Banners are preloaded first so the
  /// bottom banner can be shown the moment the home screen appears.
  Future<void> initialize() async {
    // Banners first: they are what the user sees right away.
    preloadBanners();
    // Full-screen ads are not needed in the first seconds. Loading them all
    // at once with the banners made every request slower (a measured ~16
    // simultaneous requests at startup), so stagger them.
    Future.delayed(const Duration(seconds: 4), () {
      _loadInterstitial();
      loadAppOpenAd();
    });
    Future.delayed(const Duration(seconds: 8), () {
      _loadRewarded();
      _loadRewardedInterstitial();
    });
  }

  // ------------------- Banners -------------------

  /// Number of loaded banners kept ready (bottom banner + next list banner).
  static const _bannerPoolSize = 2;
  final List<BannerAd> _bannerPool = [];
  int _bannersLoading = 0;

  AnchoredAdaptiveBannerAdSize? _bannerSize;
  int? _bannerSizeWidth;

  /// Height to reserve for an adaptive banner before it arrives, so content
  /// doesn't jump when the ad appears.
  double get adaptiveBannerHeight => _bannerSize?.height.toDouble() ?? 56;

  Future<AnchoredAdaptiveBannerAdSize?> _adaptiveSize() async {
    final views = WidgetsBinding.instance.platformDispatcher.views;
    if (views.isEmpty) return null;
    final view = views.first;
    final width = (view.physicalSize.width / view.devicePixelRatio).truncate();
    if (width <= 0) return null;
    if (_bannerSize != null && _bannerSizeWidth == width) return _bannerSize;
    _bannerSize =
        await AdSize.getCurrentOrientationAnchoredAdaptiveBannerAdSize(width);
    _bannerSizeWidth = width;
    return _bannerSize;
  }

  /// Loads one banner and completes with it once it has an ad, or with null
  /// (no consent, ad-free, no fill, error). [size] defaults to a full-width
  /// anchored adaptive banner.
  Future<BannerAd?> loadBanner({AdSize? size, String label = 'Banner'}) async {
    if (RewardService().isAdFree()) return null;
    if (!await ConsentService().checkCanRequestAds()) return null;
    final adSize = size ?? await _adaptiveSize();
    if (adSize == null) return null;

    final completer = Completer<BannerAd?>();
    var loadedOnce = false;
    final ad = BannerAd(
      size: adSize,
      adUnitId: bannerId,
      request: const AdRequest(),
      listener: BannerAdListener(
        onAdLoaded: (ad) {
          if (loadedOnce) return; // auto-refresh, nothing to do
          loadedOnce = true;
          logAdSource(label, ad.responseInfo);
          completer.complete(ad as BannerAd);
        },
        onAdFailedToLoad: (ad, error) {
          // A failed *refresh* keeps showing the previous creative; only a
          // failed first load means there is no ad.
          if (loadedOnce) return;
          debugPrint("❌ $label failed to load: $error");
          ad.dispose();
          completer.complete(null);
        },
      ),
    );
    ad.load();
    return completer.future;
  }

  /// At most this many banner requests run at the same time. More parallel
  /// requests only slow each other down.
  static const _maxConcurrentBannerLoads = 2;
  final List<Completer<BannerAd?>> _bannerWaiters = [];
  int _bannerFailures = 0;

  /// Keep [_bannerPoolSize] adaptive banners loaded and waiting.
  void preloadBanners() => _fillBanners();

  /// An adaptive banner for a widget: a ready one immediately, otherwise the
  /// next one that finishes loading (served in request order, so the first
  /// widgets on screen get theirs first). Completes with null on failure.
  Future<BannerAd?> obtainBanner() {
    if (RewardService().isAdFree()) return Future.value(null);
    if (_bannerPool.isNotEmpty) {
      final ad = _bannerPool.removeAt(0);
      _fillBanners();
      return Future.value(ad);
    }
    final waiter = Completer<BannerAd?>();
    _bannerWaiters.add(waiter);
    _bannerFailures = 0; // a real request: try again even after failures
    _fillBanners();
    return waiter.future;
  }

  /// Give back a loaded banner that was never displayed (its widget went
  /// away while waiting), so it is not wasted.
  void returnBanner(BannerAd ad) {
    if (_bannerWaiters.isNotEmpty) {
      _bannerWaiters.removeAt(0).complete(ad);
    } else {
      _bannerPool.insert(0, ad);
    }
  }

  void _fillBanners() {
    if (RewardService().isAdFree()) return;
    final wanted = _bannerWaiters.isEmpty
        ? _bannerPoolSize
        : _bannerWaiters.length;
    while (_bannersLoading < _maxConcurrentBannerLoads &&
        _bannerPool.length + _bannersLoading < wanted) {
      _bannersLoading++;
      loadBanner(label: 'Banner').then((ad) {
        _bannersLoading--;
        if (ad != null) {
          _bannerFailures = 0;
          returnBanner(ad); // serve the oldest waiter, else keep in pool
          _fillBanners();
          return;
        }
        // Failed (no fill / network / no consent): let one waiter collapse,
        // then back off instead of hammering the ad server.
        if (_bannerWaiters.isNotEmpty) {
          _bannerWaiters.removeAt(0).complete(null);
        }
        _bannerFailures++;
        if (_bannerFailures <= 5) {
          Future.delayed(Duration(seconds: 10 * _bannerFailures), _fillBanners);
        }
      });
    }
  }

  /// An already-loaded adaptive banner, or null if none is ready yet. The
  /// caller owns (and must dispose) the returned ad.
  BannerAd? takePreloadedBanner() {
    if (RewardService().isAdFree()) return null;
    final ad = _bannerPool.isEmpty ? null : _bannerPool.removeAt(0);
    preloadBanners(); // refill in the background
    return ad;
  }

  static String get bannerId {
    if (Platform.isIOS) return AdConfig.iosBanner;
    return AdConfig.androidBanner;
  }

  static String get interstitialId {
    if (Platform.isIOS) return AdConfig.iosInterstitial;
    return AdConfig.androidInterstitial;
  }

  static String get rewardedId {
    if (Platform.isIOS) return AdConfig.iosRewarded;
    return AdConfig.androidRewarded;
  }

  static String get appOpenId {
    if (Platform.isIOS) return AdConfig.iosAppOPen;
    return AdConfig.androidAppOPen;
  }

  static String get rewardedInterstitialId {
    if (Platform.isIOS) {
      return AdConfig.iosRewardedInterstitial;
    }
    return AdConfig.androidRewardedInterstitial;
  }

  /// Logs which ad network actually served a loaded ad (AdMob, Unity Ads, etc.).
  /// Reads the mediation response info populated once an ad finishes loading.
  static void logAdSource(String label, ResponseInfo? responseInfo) {
    final loaded = responseInfo?.loadedAdapterResponseInfo;
    final source = loaded?.adSourceName ?? 'Unknown';
    debugPrint('AdSource[$label] served by: $source '
        '(adapter: ${loaded?.adapterClassName ?? 'n/a'})');
  }

  AppOpenAd? _appOpenAd;

  void loadAppOpenAd() {
    AppOpenAd.load(
      adUnitId: appOpenId, // replace
      request: const AdRequest(),
      adLoadCallback: AppOpenAdLoadCallback(
        onAdLoaded: (ad) {
          _appOpenAd = ad;
          debugPrint("OPen : ✅ AppOpenAd loaded");
          logAdSource('AppOpen', ad.responseInfo);
        },
        onAdFailedToLoad: (error) {
          debugPrint("OPen : ❌ Failed to load AppOpenAd: $error");
        },
      ),
    );
  }

  Future<void> showAppOpenAd() async {
    // Check consent before showing ads
    final canRequestAds = await ConsentService().checkCanRequestAds();
    if (!canRequestAds) {
      debugPrint("🔒 AdService - Cannot show app open ad: no consent");
      return;
    }

    // Check if user has ad-free status
    if (RewardService().isAdFree()) {
      debugPrint(
        "🔒 AdService - User has ad-free status, skipping app open ad",
      );
      return;
    }

    if (_appOpenAd == null) {
      debugPrint("⚠️ Tried to show before loaded");
      return;
    }

    _appOpenAd!.fullScreenContentCallback = FullScreenContentCallback(
      onAdDismissedFullScreenContent: (ad) {
        debugPrint("OPen : Ad dismissed");
        ad.dispose();
        _appOpenAd = null;
        loadAppOpenAd(); // preload again
      },
      onAdFailedToShowFullScreenContent: (ad, error) {
        debugPrint("OPen : Failed to show ad: $error");
        ad.dispose();
        _appOpenAd = null;
        loadAppOpenAd();
      },
    );

    _appOpenAd!.show();
  }

  Future<void> _loadInterstitial() async {
    await InterstitialAd.load(
      adUnitId: interstitialId,
      request: const AdRequest(),
      adLoadCallback: InterstitialAdLoadCallback(
        onAdLoaded: (ad) {
          _interstitialAd = ad;
          logAdSource('Interstitial', ad.responseInfo);
        },
        onAdFailedToLoad: (_) => _interstitialAd = null,
      ),
    );
  }

  Future<void> _loadRewarded() async {
    await RewardedAd.load(
      adUnitId: rewardedId,
      request: const AdRequest(),
      rewardedAdLoadCallback: RewardedAdLoadCallback(
        onAdLoaded: (ad) {
          _rewardedAd = ad;
          logAdSource('Rewarded', ad.responseInfo);
        },
        onAdFailedToLoad: (_) => _rewardedAd = null,
      ),
    );
  }

  Future<void> _loadRewardedInterstitial() async {
    await RewardedInterstitialAd.load(
      adUnitId: rewardedInterstitialId,
      request: const AdRequest(),
      rewardedInterstitialAdLoadCallback: RewardedInterstitialAdLoadCallback(
        onAdLoaded: (ad) {
          _rewardedInterstitialAd = ad;
          logAdSource('RewardedInterstitial', ad.responseInfo);
        },
        onAdFailedToLoad: (_) => _rewardedInterstitialAd = null,
      ),
    );
  }

  Future<void> showRandomOpenAd() async {
    final choice = Random().nextInt(5); // 0 none, 1 interstitial, 2 rewarded

    print("Random choice: $choice");
    if (choice == 1) {
      await showInterstitial();
    } else if (choice == 2) {
      await showRewarded(onReward: (_) {});
    }
  }

  Future<int> showRandomBottomAd() async {
    final choice = Random().nextInt(1); // 0 none, 1 interstitial, 2 rewarded
    if (choice == 1) {
      return 1;
    }
    return 0;
  }

  Future<void> showInterstitial() async {
    // Check consent before showing ads
    final canRequestAds = await ConsentService().checkCanRequestAds();
    if (!canRequestAds) {
      debugPrint("🔒 AdService - Cannot show interstitial ad: no consent");
      return;
    }

    // Check if user has ad-free status
    if (RewardService().isAdFree()) {
      debugPrint(
        "🔒 AdService - User has ad-free status, skipping interstitial",
      );
      return;
    }

    final ad = _interstitialAd;
    if (ad == null) {
      debugPrint("⚠️ AdService - Interstitial ad not loaded yet");
      return;
    }

    ad.fullScreenContentCallback = FullScreenContentCallback(
      onAdDismissedFullScreenContent: (ad) {
        ad.dispose();
        _interstitialAd = null;
        _loadInterstitial();
      },
      onAdFailedToShowFullScreenContent: (ad, _) {
        ad.dispose();
        _interstitialAd = null;
        _loadInterstitial();
      },
    );
    await ad.show();
  }

  Future<void> showRewarded({
    required void Function(RewardItem) onReward,
  }) async {
    // Check consent before showing ads
    final canRequestAds = await ConsentService().checkCanRequestAds();
    if (!canRequestAds) {
      debugPrint("🔒 AdService - Cannot show rewarded ad: no consent");
      return;
    }

    final ad = _rewardedAd;
    if (ad == null) {
      debugPrint("⚠️ AdService - Rewarded ad not loaded yet");
      return;
    }
    ad.fullScreenContentCallback = FullScreenContentCallback(
      onAdDismissedFullScreenContent: (ad) {
        ad.dispose();
        _rewardedAd = null;
        _loadRewarded();
      },
      onAdFailedToShowFullScreenContent: (ad, _) {
        ad.dispose();
        _rewardedAd = null;
        _loadRewarded();
      },
    );
    if (policy) {
      // Show ad and grant reward when user completes it
      await ad.show(
        onUserEarnedReward: (_, reward) {
          debugPrint(
            "✅ AdService - User earned reward: ${reward.amount} ${reward.type}",
          );
          // Grant 60 minutes (1 hour) of ad-free experience
          RewardService().grantAdFreePeriod(60);
          onReward(reward);
        },
      );
    } else {
      await ad.show(onUserEarnedReward: (_, reward) => onReward(reward));
    }
  }

  Future<void> showAppResumeAd(BuildContext context) async {
    // Check consent before showing ads
    final canRequestAds = await ConsentService().checkCanRequestAds();
    if (!canRequestAds) {
      debugPrint("🔒 AdService - Cannot show app resume ad: no consent");
      if (context.mounted) {
        Navigator.pop(context);
      }
      return;
    }

    final ad = _rewardedInterstitialAd;
    if (ad == null) return;
    ad.fullScreenContentCallback = FullScreenContentCallback(
      onAdDismissedFullScreenContent: (ad) {
        ad.dispose();
        _rewardedInterstitialAd = null;
        _loadRewardedInterstitial();
      },
      onAdFailedToShowFullScreenContent: (ad, _) {
        ad.dispose();
        _rewardedInterstitialAd = null;
        _loadRewardedInterstitial();
      },
    );
    await ad.show(onUserEarnedReward: (_, reward) {});
    if (context.mounted) {
      Navigator.pop(context);
    }
  }

  /// Show interstitial ad between content transitions
  /// This is acceptable per AdMob policy when shown after user actions
  /// (e.g., after reading multiple articles)
  Future<void> showInterstitialAfterContentTransition() async {
    // Check consent before showing ads
    final canRequestAds = await ConsentService().checkCanRequestAds();
    if (!canRequestAds) {
      debugPrint("🔒 AdService - Cannot show interstitial ad: no consent");
      return;
    }

    // Check if user has ad-free status
    if (RewardService().isAdFree()) {
      debugPrint(
        "🔒 AdService - User has ad-free status, skipping interstitial",
      );
      return;
    }

    final ad = _interstitialAd;
    if (ad == null) {
      debugPrint("⚠️ AdService - Interstitial ad not loaded yet");
      return;
    }

    ad.fullScreenContentCallback = FullScreenContentCallback(
      onAdDismissedFullScreenContent: (ad) {
        ad.dispose();
        _interstitialAd = null;
        _loadInterstitial();
      },
      onAdFailedToShowFullScreenContent: (ad, _) {
        ad.dispose();
        _interstitialAd = null;
        _loadInterstitial();
      },
    );
    await ad.show();
  }
}
