import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:addis_tips/core/consent/consent_service.dart';
import 'package:addis_tips/core/services/reward_service.dart';
import '../core/ads/ad_service.dart';

class AdaptiveBannerAdWidget extends StatefulWidget {
  final EdgeInsetsGeometry? margin;
  const AdaptiveBannerAdWidget({super.key, this.margin});

  @override
  State<AdaptiveBannerAdWidget> createState() => _AdaptiveBannerAdWidgetState();
}

class _AdaptiveBannerAdWidgetState extends State<AdaptiveBannerAdWidget> {
  static const _maxRetries = 3;

  BannerAd? _ad;
  bool _loaded = false;
  bool _started = false;
  bool _loading = false;
  int _retries = 0;
  Timer? _retryTimer;
  final _consent = ConsentService();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // didChangeDependencies fires again on theme/MediaQuery changes; start
    // loading only once per widget.
    if (_started) return;
    _started = true;
    _loadAd();
  }

  /// Fires when consent becomes available (e.g. after the consent form).
  void _onConsentChanged() {
    if (_consent.canRequestAdsNotifier.value && _ad == null) _loadAd();
  }

  Future<void> _loadAd() async {
    if (_loading || _ad != null) return;
    _loading = true;
    try {
      // Check if user has ad-free status
      if (RewardService().isAdFree()) {
        debugPrint(
          "🔒 AdaptiveBannerAdWidget - User has ad-free status, skipping ad",
        );
        return;
      }

      final canRequestAds = await _consent.checkCanRequestAds();
      if (!mounted) return;
      if (!canRequestAds) {
        // Not allowed *yet*: wait for consent instead of giving up forever.
        debugPrint(
          "🔒 AdaptiveBannerAdWidget - No consent yet, waiting for it",
        );
        _consent.canRequestAdsNotifier
          ..removeListener(_onConsentChanged)
          ..addListener(_onConsentChanged);
        return;
      }
      _consent.canRequestAdsNotifier.removeListener(_onConsentChanged);

      final AnchoredAdaptiveBannerAdSize? size =
          await AdSize.getCurrentOrientationAnchoredAdaptiveBannerAdSize(
            MediaQuery.of(context).size.width.truncate(),
          );
      if (!mounted) return;

      if (size == null) {
        debugPrint("❌ Unable to get adaptive banner size.");
        return;
      }

      final BannerAd ad = BannerAd(
        size: size,
        adUnitId: AdService.bannerId, // your AdMob unit id
        listener: BannerAdListener(
          onAdLoaded: (ad) {
            // Widget gone: dispose() below already released this ad.
            if (!mounted) return;
            _retries = 0;
            setState(() => _loaded = true);
            AdService.logAdSource('Banner', ad.responseInfo);
          },
          onAdFailedToLoad: (ad, error) {
            debugPrint("❌ Failed to load adaptive banner: $error");
            ad.dispose();
            if (_ad == ad) _ad = null;
            _scheduleRetry();
          },
        ),
        request: const AdRequest(),
      );

      _ad = ad;
      await ad.load();
    } finally {
      _loading = false;
    }
  }

  /// No fill / network errors are common; retry a few times with backoff.
  void _scheduleRetry() {
    if (!mounted || _retries >= _maxRetries) return;
    _retries++;
    final delay = Duration(seconds: 15 * _retries); // 15s, 30s, 45s
    debugPrint("🔁 AdaptiveBannerAdWidget - retry #$_retries in $delay");
    _retryTimer?.cancel();
    _retryTimer = Timer(delay, () {
      if (mounted) _loadAd();
    });
  }

  @override
  void dispose() {
    _retryTimer?.cancel();
    _consent.canRequestAdsNotifier.removeListener(_onConsentChanged);
    _ad?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_loaded || _ad == null) return const SizedBox.shrink();

    return Container(
      margin: widget.margin ?? const EdgeInsets.symmetric(vertical: 8),
      alignment: Alignment.center,
      width: _ad!.size.width.toDouble(),
      height: _ad!.size.height.toDouble(),
      child: AdWidget(ad: _ad!),
    );
  }
}
