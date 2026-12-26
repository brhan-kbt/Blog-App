import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:addis_tips/core/services/reward_service.dart';

import '../core/ads/ad_service.dart';
import '../core/consent/consent_service.dart';

/// Fixed-size banner (e.g. the 380x280 ad inside a post). Takes no space
/// until an ad is ready. Retries after no-fill or network errors, and loads
/// when consent is given later.
class BannerAdWidget extends StatefulWidget {
  final EdgeInsetsGeometry? margin;
  final AdSize size;
  const BannerAdWidget({super.key, this.margin, this.size = AdSize.banner});

  @override
  State<BannerAdWidget> createState() => _BannerAdWidgetState();
}

class _BannerAdWidgetState extends State<BannerAdWidget> {
  static const _maxRetries = 3;

  BannerAd? _ad;
  bool _loading = false;
  int _retries = 0;
  Timer? _retryTimer;
  final _consent = ConsentService();

  @override
  void initState() {
    super.initState();
    if (RewardService().isAdFree()) return;
    _load();
  }

  Future<void> _load() async {
    if (_loading || _ad != null) return;
    _loading = true;
    try {
      final allowed = await _consent.checkCanRequestAds();
      if (!mounted) return;
      if (!allowed) {
        // Not allowed *yet*: wait for consent instead of retrying.
        _consent.canRequestAdsNotifier
          ..removeListener(_onConsentChanged)
          ..addListener(_onConsentChanged);
        return;
      }
      _consent.canRequestAdsNotifier.removeListener(_onConsentChanged);

      final ad = await AdService.instance.loadBanner(
        size: widget.size,
        label: 'served by Banner',
      );
      if (!mounted) {
        ad?.dispose();
        return;
      }
      if (ad == null) {
        _scheduleRetry();
        return;
      }
      setState(() => _ad = ad);
    } finally {
      _loading = false;
    }
  }

  /// Fires when consent becomes available (e.g. after the consent form).
  void _onConsentChanged() {
    if (_consent.canRequestAdsNotifier.value) _load();
  }

  /// Same backoff as the bottom banner: 15s, 30s, 45s, then give up.
  void _scheduleRetry() {
    if (_retries >= _maxRetries) return;
    _retries++;
    _retryTimer?.cancel();
    _retryTimer = Timer(Duration(seconds: 15 * _retries), () {
      if (mounted) _load();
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
    final margin = widget.margin ?? const EdgeInsets.only(top: 8, bottom: 8);

    // Nothing is shown until the ad is ready (or if there is no ad).
    if (_ad == null) return const SizedBox.shrink();

    return Container(
      alignment: Alignment.center,
      margin: margin,
      width: double.infinity,
      height: _ad!.size.height.toDouble(),
      child: AdWidget(ad: _ad!),
    );
  }
}
