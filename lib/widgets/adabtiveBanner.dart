import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:addis_tips/core/consent/consent_service.dart';
import 'package:addis_tips/core/services/reward_service.dart';
import '../core/ads/ad_service.dart';

/// Full-width anchored adaptive banner.
///
/// - Uses a banner preloaded by [AdService] when one is ready, so it shows
///   instantly.
/// - Reserves the banner's height while loading, so content does not jump
///   when the ad arrives.
/// - Waits for consent instead of giving up, and retries after no-fill.
class AdaptiveBannerAdWidget extends StatefulWidget {
  final EdgeInsetsGeometry? margin;
  const AdaptiveBannerAdWidget({super.key, this.margin});

  @override
  State<AdaptiveBannerAdWidget> createState() => _AdaptiveBannerAdWidgetState();
}

enum _BannerState { loading, shown, hidden }

class _AdaptiveBannerAdWidgetState extends State<AdaptiveBannerAdWidget> {
  static const _maxRetries = 3;

  BannerAd? _ad;
  _BannerState _state = _BannerState.loading;
  bool _loading = false;
  int _retries = 0;
  Timer? _retryTimer;
  final _consent = ConsentService();

  @override
  void initState() {
    super.initState();
    if (RewardService().isAdFree()) {
      _state = _BannerState.hidden;
      return;
    }
    // Fast path: a banner is already loaded and waiting.
    final ready = AdService.instance.takePreloadedBanner();
    if (ready != null) {
      _ad = ready;
      _state = _BannerState.shown;
      return;
    }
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
      final allowed = await _consent.checkCanRequestAds();
      if (!mounted) return;
      if (!allowed) {
        // Not allowed *yet*: collapse and wait for consent.
        _consent.canRequestAdsNotifier
          ..removeListener(_onConsentChanged)
          ..addListener(_onConsentChanged);
        setState(() => _state = _BannerState.hidden);
        return;
      }
      _consent.canRequestAdsNotifier.removeListener(_onConsentChanged);

      // Ready one, or wait our turn in the shared banner queue.
      final ad = await AdService.instance.obtainBanner();
      if (!mounted) {
        // Never displayed: hand it to the next banner instead of wasting it.
        if (ad != null) AdService.instance.returnBanner(ad);
        return;
      }
      if (ad == null) {
        setState(() => _state = _BannerState.hidden);
        _scheduleRetry();
        return;
      }
      _retries = 0;
      setState(() {
        _ad = ad;
        _state = _BannerState.shown;
      });
    } finally {
      _loading = false;
    }
  }

  /// No fill / network errors are common; retry a few times with backoff.
  void _scheduleRetry() {
    if (!mounted || _retries >= _maxRetries) return;
    _retries++;
    final delay = Duration(seconds: 15 * _retries); // 15s, 30s, 45s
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
    final margin = widget.margin ?? const EdgeInsets.symmetric(vertical: 8);

    switch (_state) {
      case _BannerState.hidden:
      case _BannerState.loading:
        // Nothing is shown until the ad is ready.
        return const SizedBox.shrink();
      case _BannerState.shown:
        final ad = _ad!;
        return Container(
          margin: margin,
          alignment: Alignment.center,
          width: ad.size.width.toDouble(),
          height: ad.size.height.toDouble(),
          child: AdWidget(ad: ad),
        );
    }
  }
}
