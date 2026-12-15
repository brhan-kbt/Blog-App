import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:addis_tips/core/consent/consent_service.dart';
import 'package:addis_tips/core/services/reward_service.dart';

import '../core/ads/ad_service.dart';

class BannerAdWidget extends StatefulWidget {
  final EdgeInsetsGeometry? margin;
  final AdSize size;
  const BannerAdWidget({super.key, this.margin, this.size = AdSize.banner});

  @override
  State<BannerAdWidget> createState() => _BannerAdWidgetState();
}

class _BannerAdWidgetState extends State<BannerAdWidget> {
  BannerAd? _ad;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    loadAd();
    // _ad = BannerAd(
    //   size: widget.size,
    //   adUnitId: AdService.bannerId,
    //   listener: BannerAdListener(
    //     onAdLoaded: (ad) => setState(() => _loaded = true),
    //     onAdFailedToLoad: (ad, error) {
    //       ad.dispose();
    //       setState(() => _loaded = false);
    //     },
    //   ),
    //   request: const AdRequest(),
    // )..load();
  }

  void loadAd() async {
    // Check if user has ad-free status
    if (RewardService().isAdFree()) {
      debugPrint(
        "🔒 AdaptiveBannerAdWidget - User has ad-free status, skipping ad",
      );
      return;
    }
    final canRequestAds = await ConsentService().checkCanRequestAds();
    if (!canRequestAds) {
      debugPrint("🔒 AdaptiveBannerAdWidget - Cannot load ad: no consent");
      return;
    }
    if (!mounted) return;

    _ad = BannerAd(
      size: widget.size,
      adUnitId: AdService.bannerId,
      listener: BannerAdListener(
        // onAdLoaded: (ad) => setState(() => _loaded = true),
        onAdLoaded: (ad) {
          if (!mounted) return;
          setState(() => _loaded = true);
          AdService.logAdSource('served by Banner', ad.responseInfo);
        },
        onAdFailedToLoad: (ad, error) {
          ad.dispose();
          _ad = null;
          if (mounted) setState(() => _loaded = false);
        },
      ),
      request: const AdRequest(),
    )..load();
  }

  @override
  void dispose() {
    _ad?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_loaded || _ad == null) return const SizedBox.shrink();
    return Container(
      // decoration: BoxDecoration(
      //   color: Brightness.light == Theme.of(context).brightness
      //       ? const Color.fromARGB(255, 220, 255, 234)
      //       : Color.fromARGB(255, 13, 23, 13),
      //   borderRadius: BorderRadius.circular(10),
      // ),
      alignment: Alignment.centerLeft,
      margin: widget.margin ?? const EdgeInsets.only(top: 8, bottom: 8),
      width: double.infinity,
      height: _ad!.size.height.toDouble(),
      child: AdWidget(ad: _ad!),
    );
  }
}
