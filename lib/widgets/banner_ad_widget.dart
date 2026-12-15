import 'package:flutter/material.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:selam_pro/core/services/reward_service.dart';

import '../core/ads/ad_service.dart';

/// Fixed-size banner (e.g. the 380x280 ad inside a post). Reserves its space
/// while loading so the article text does not jump when the ad arrives.
class BannerAdWidget extends StatefulWidget {
  final EdgeInsetsGeometry? margin;
  final AdSize size;
  const BannerAdWidget({super.key, this.margin, this.size = AdSize.banner});

  @override
  State<BannerAdWidget> createState() => _BannerAdWidgetState();
}

class _BannerAdWidgetState extends State<BannerAdWidget> {
  BannerAd? _ad;

  @override
  void initState() {
    super.initState();
    if (RewardService().isAdFree()) return;
    _load();
  }

  Future<void> _load() async {
    final ad = await AdService.instance.loadBanner(
      size: widget.size,
      label: 'served by Banner',
    );
    if (!mounted) {
      ad?.dispose();
      return;
    }
    setState(() => _ad = ad);
  }

  @override
  void dispose() {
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
