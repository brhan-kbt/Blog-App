import 'package:flutter/material.dart';
import 'package:flutter_html/flutter_html.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:in_app_review/in_app_review.dart';
import 'package:jara_tech/core/ads/ad_service.dart';
import 'package:jara_tech/core/services/reward_service.dart';
import 'package:jara_tech/modules/settings/pages/push_notification_page.dart';
import 'package:jara_tech/widgets/privacy_options_button.dart';
import 'package:path_provider/path_provider.dart';
import 'package:jara_tech/core/theme/app_palette.dart';
import 'package:jara_tech/core/theme/theme_service.dart';
import 'package:jara_tech/modules/settings/pages/about_page.dart';
import 'package:jara_tech/modules/settings/pages/privacy_policy_page.dart';
import 'package:jara_tech/modules/settings/pages/publisher_info_page.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/state/blog_store.dart';
import '../../core/consent/consent_service.dart';

// ─── Palette helpers ──────────────────────────────────────────────────────────

const _kBlue = Color(0xFF0078C8);
const _kPurple = Color(0xFF7C3AED);
const _kGreen = Color(0xFF16A34A);
const _kOrange = Color(0xFFEA580C);
const _kRed = Color(0xFFDC2626);
const _kTeal = Color(0xFF0891B2);
const _kPink = Color(0xFFDB2777);
const _kAmber = Color(0xFFD97706);

// ─── Main Page ────────────────────────────────────────────────────────────────

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  static void _snack(String title, String message) {
    Get.snackbar(
      title,
      message,
      snackPosition: SnackPosition.BOTTOM,
      margin: const EdgeInsets.all(12),
      duration: const Duration(seconds: 2),
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = Get.find<BlogStore>();
    final isDark = Get.isDarkMode;

    return Scaffold(
      backgroundColor: Theme.of(context).colorScheme.surface,
      body: Obx(() {
        if (store.isLoadingSettings.value) {
          return const Center(child: CircularProgressIndicator());
        }

        final settings = store.settings.value;
        if (settings == null) {
          return const Center(child: Text("No settings available"));
        }

        final policy = store.adpExist.value;

        return CustomScrollView(
          physics: const BouncingScrollPhysics(),
          slivers: [
            // ── Sliver App Bar with hero header ──
            _SettingsSliverHeader(isDark: isDark),

            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
              sliver: SliverList(
                delegate: SliverChildListDelegate([
                  // Privacy options (hidden widget, kept for compliance)
                  const Opacity(opacity: 0, child: SizedBox(height: 0)),
                  _HiddenPrivacyOptions(),

                  // ── Rewards ──
                  if (policy) ...[
                    _SectionLabel(
                      label: 'Rewards',
                      icon: Icons.stars_rounded,
                      color: _kAmber,
                    ),
                    _ModernCard(children: [_RewardedAdTile()]),
                    const SizedBox(height: 20),
                  ],

                  // ── General ──
                  _SectionLabel(
                    label: 'General',
                    icon: Icons.tune_rounded,
                    color: _kBlue,
                  ),
                  _ModernCard(
                    children: [
                      _IconTile(
                        icon: isDark
                            ? Icons.dark_mode_rounded
                            : Icons.light_mode_rounded,
                        iconColor: _kPurple,
                        title: 'Dark Mode',
                        subtitle: 'Better eyesight & power saving',
                        trailing: _AnimatedSwitch(
                          value: isDark,
                          onChanged: (v) {
                            final themeSvc = Get.find<ThemeService>();
                            themeSvc.set(v ? ThemeMode.dark : ThemeMode.light);
                          },
                        ),
                        onTap: () {
                          final themeSvc = Get.find<ThemeService>();
                          themeSvc.set(
                            isDark ? ThemeMode.light : ThemeMode.dark,
                          );
                        },
                      ),
                      _TileDivider(),
                      _IconTile(
                        icon: Icons.notifications_active_rounded,
                        iconColor: _kBlue,
                        title: 'Push Notifications',
                        subtitle: 'Manage notification settings',
                        onTap: () => Get.to(() => PushNotificationPage()),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),

                  // ── Storage ──
                  _SectionLabel(
                    label: 'Storage',
                    icon: Icons.storage_rounded,
                    color: _kTeal,
                  ),
                  _ModernCard(
                    children: [
                      _IconTile(
                        icon: Icons.cleaning_services_rounded,
                        iconColor: _kTeal,
                        title: 'Clear Cache',
                        subtitle: 'Free up device storage',
                        onTap: () async {
                          try {
                            await GetStorage().erase();
                            imageCache.clear();
                            imageCache.clearLiveImages();
                            final tempDir = await getTemporaryDirectory();
                            if (tempDir.existsSync()) {
                              tempDir.deleteSync(recursive: true);
                            }
                            _snack('Cache', 'Cache cleared successfully');
                          } catch (e) {
                            _snack('Cache', 'Failed to clear: $e');
                          }
                        },
                      ),
                      _TileDivider(),
                      _IconTile(
                        icon: Icons.manage_search_rounded,
                        iconColor: _kOrange,
                        title: 'Clear Search History',
                        subtitle: 'Remove all past searches',
                        onTap: () {
                          store.clearRecentSearches();
                          _snack('Search', 'Search history cleared');
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),

                  // ── Privacy ──
                  _SectionLabel(
                    label: 'Privacy',
                    icon: Icons.shield_rounded,
                    color: _kGreen,
                  ),
                  _ModernCard(
                    children: [
                      _IconTile(
                        icon: Icons.policy_rounded,
                        iconColor: _kGreen,
                        title: 'Privacy Policy',
                        onTap: () => Get.to(
                          () => PrivacyPolicyPage(
                            content: settings.privacyPolicy ?? "Not available",
                          ),
                        ),
                      ),
                      _TileDivider(),
                      _IconTile(
                        icon: Icons.info_outline_rounded,
                        iconColor: _kBlue,
                        title: 'About Us',
                        onTap: () => Get.to(
                          () => PublisherInfoPage(
                            content: settings.publisher_info ?? "Not available",
                          ),
                        ),
                      ),
                      // _TileDivider(),
                      // _IconTile(
                      //   icon: Icons.privacy_tip_rounded,
                      //   iconColor: _kPink,
                      //   title: 'Privacy Settings',
                      //   subtitle: 'Manage your ad preferences',
                      //   onTap: () async {
                      //     try {
                      //       await ConsentService().showPrivacyOptionsForm();
                      //     } catch (e) {
                      //       debugPrint(
                      //         "🔒 Settings - Error showing privacy options: $e",
                      //       );
                      //       _snack(
                      //         'Privacy Settings',
                      //         'Failed to open privacy settings',
                      //       );
                      //     }
                      //   },
                      // ),
                    ],
                  ),
                  const SizedBox(height: 20),

                  // ── About the App ──
                  _SectionLabel(
                    label: 'About the App',
                    icon: Icons.apps_rounded,
                    color: _kRed,
                  ),
                  _ModernCard(
                    children: [
                      _IconTile(
                        icon: Icons.info_rounded,
                        iconColor: _kRed,
                        title: 'About App',
                        onTap: () => Get.bottomSheet(
                          AboutPage(
                            content: settings.aboutUs ?? "Not available",
                          ),
                          backgroundColor: Colors.white,
                          shape: const RoundedRectangleBorder(
                            borderRadius: BorderRadius.only(
                              topLeft: Radius.circular(24.0),
                              topRight: Radius.circular(24.0),
                            ),
                          ),
                        ),
                      ),
                      _TileDivider(),
                      _IconTile(
                        icon: Icons.star_rounded,
                        iconColor: _kAmber,
                        title: 'Rate Us',
                        subtitle: 'Love the app? Leave a review!',
                        onTap: () async {
                          final inAppReview = InAppReview.instance;
                          if (await inAppReview.isAvailable()) {
                            inAppReview.requestReview();
                          } else {
                            inAppReview.openStoreListing(
                              appStoreId: "com.blog.birhanu",
                            );
                          }
                        },
                      ),
                      _TileDivider(),
                      _IconTile(
                        icon: Icons.share_rounded,
                        iconColor: _kPurple,
                        title: 'Share with Friends',
                        subtitle: 'Spread the word',
                        onTap: () {
                          Share.share(
                            "Check out Jara Tech App: https://play.google.com/store/apps/details?id=com.brhan.jaratech",
                          );
                        },
                      ),
                      _TileDivider(),
                      _IconTile(
                        icon: Icons.grid_view_rounded,
                        iconColor: _kTeal,
                        title: 'More Apps',
                        subtitle: 'Explore our other apps',
                        onTap: () async {
                          final uri = Uri.parse(
                            "https://play.google.com/store/apps/dev?id=5407164320419796496",
                          );
                          if (await canLaunchUrl(uri)) {
                            await launchUrl(
                              uri,
                              mode: LaunchMode.externalApplication,
                            );
                          } else {
                            throw 'Could not launch $uri';
                          }
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),

                  // ── Footer version label ──
                  Center(
                    child: Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        'Jara Tech • Made with ♥',
                        style: TextStyle(
                          fontSize: 12,
                          color: Theme.of(
                            context,
                          ).colorScheme.onSurface.withOpacity(0.35),
                          letterSpacing: 0.5,
                        ),
                      ),
                    ),
                  ),
                ]),
              ),
            ),
          ],
        );
      }),
    );
  }
}

// ─── Hidden privacy widget (for compliance) ───────────────────────────────────

class _HiddenPrivacyOptions extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return const Offstage(child: PrivacyOptionsButton());
  }
}

// ─── Sliver Header ────────────────────────────────────────────────────────────

class _SettingsSliverHeader extends StatelessWidget {
  final bool isDark;
  const _SettingsSliverHeader({required this.isDark});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return SliverAppBar(
      expandedHeight: 110,
      pinned: true,
      stretch: true,
      elevation: 0,
      backgroundColor: cs.surface,
      // Back button — left side
      leading: IconButton(
        icon: Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            color: cs.onSurface.withOpacity(0.08),
            shape: BoxShape.circle,
          ),
          child: Icon(Icons.arrow_back_rounded, size: 18, color: cs.onSurface),
        ),
        onPressed: () => Navigator.of(context).pop(),
      ),
      // "Settings" label — right side, always anchored here
      actions: [
        Padding(
          padding: const EdgeInsets.only(right: 20),
          child: Align(
            alignment: Alignment.centerRight,
            child: Text(
              'Settings',
              style: TextStyle(
                color: cs.onSurface,
                fontWeight: FontWeight.w800,
                fontSize: 20,
                letterSpacing: -0.5,
              ),
            ),
          ),
        ),
      ],
      flexibleSpace: FlexibleSpaceBar(
        collapseMode: CollapseMode.parallax,
        background: _HeaderBackground(isDark: isDark),
      ),
    );
  }
}

class _HeaderBackground extends StatelessWidget {
  final bool isDark;
  const _HeaderBackground({required this.isDark});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return Stack(
      fit: StackFit.expand,
      children: [
        // Gradient background
        Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: isDark
                  ? [const Color(0xFF0D1B2A), const Color(0xFF1A1035)]
                  : [const Color(0xFFEFF6FF), const Color(0xFFF5F0FF)],
            ),
          ),
        ),

        // Decorative circles
        Positioned(
          top: -20,
          right: -20,
          child: _GlowCircle(
            size: 120,
            color: _kBlue.withOpacity(isDark ? 0.18 : 0.12),
          ),
        ),
        Positioned(
          top: 30,
          right: 70,
          child: _GlowCircle(
            size: 60,
            color: _kPurple.withOpacity(isDark ? 0.14 : 0.09),
          ),
        ),

        // Bottom fade into scaffold
        Positioned(
          bottom: 0,
          left: 0,
          right: 0,
          child: Container(
            height: 40,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Colors.transparent, cs.surface],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _GlowCircle extends StatelessWidget {
  final double size;
  final Color color;
  const _GlowCircle({required this.size, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(shape: BoxShape.circle, color: color),
    );
  }
}

// ─── Section label ────────────────────────────────────────────────────────────

class _SectionLabel extends StatelessWidget {
  final String label;
  final IconData icon;
  final Color color;

  const _SectionLabel({
    required this.label,
    required this.icon,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10, top: 4),
      child: Row(
        children: [
          Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(
              color: color.withOpacity(0.15),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(icon, size: 15, color: color),
          ),
          const SizedBox(width: 8),
          Text(
            label.toUpperCase(),
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.2,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

// ─── Modern Card container ────────────────────────────────────────────────────

class _ModernCard extends StatelessWidget {
  final List<Widget> children;

  const _ModernCard({required this.children});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cs = Theme.of(context).colorScheme;

    return Container(
      decoration: BoxDecoration(
        color: isDark
            ? const Color(0xFF1A1A2E).withOpacity(0.85)
            : Colors.white,
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          BoxShadow(
            color: isDark
                ? Colors.black.withOpacity(0.3)
                : const Color(0xFF0078C8).withOpacity(0.07),
            blurRadius: 20,
            offset: const Offset(0, 4),
          ),
        ],
        border: Border.all(
          color: isDark
              ? Colors.white.withOpacity(0.06)
              : cs.outline.withOpacity(0.12),
          width: 1,
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: Column(mainAxisSize: MainAxisSize.min, children: children),
      ),
    );
  }
}

// ─── Divider ──────────────────────────────────────────────────────────────────

class _TileDivider extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 60),
      child: Divider(
        height: 1,
        thickness: 0.6,
        color: Theme.of(context).dividerColor.withOpacity(0.4),
      ),
    );
  }
}

// ─── Icon Tile ────────────────────────────────────────────────────────────────

class _IconTile extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;

  const _IconTile({
    required this.icon,
    required this.iconColor,
    required this.title,
    this.subtitle,
    this.trailing,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final hasAction = onTap != null;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            children: [
              // Icon container
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: iconColor.withOpacity(0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, size: 20, color: iconColor),
              ),
              const SizedBox(width: 14),

              // Title + subtitle
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 15,
                        color: cs.onSurface,
                        height: 1.2,
                      ),
                    ),
                    if (subtitle != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        subtitle!,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: cs.onSurface.withOpacity(0.5),
                          height: 1.3,
                        ),
                      ),
                    ],
                  ],
                ),
              ),

              // Trailing
              if (trailing != null)
                trailing!
              else if (hasAction)
                Icon(
                  Icons.chevron_right_rounded,
                  size: 18,
                  color: cs.onSurface.withOpacity(0.3),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

// ─── Animated Switch ──────────────────────────────────────────────────────────

class _AnimatedSwitch extends StatelessWidget {
  final bool value;
  final ValueChanged<bool> onChanged;
  const _AnimatedSwitch({required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return Transform.scale(
      scale: 0.85,
      child: Switch(
        value: value,
        onChanged: onChanged,
        activeColor: Colors.white,
        activeTrackColor: _kPurple,
        inactiveThumbColor: Colors.white,
        inactiveTrackColor: Colors.grey.withOpacity(0.3),
      ),
    );
  }
}

// ─── Rewarded Ad Tile ─────────────────────────────────────────────────────────

class _RewardedAdTile extends StatefulWidget {
  const _RewardedAdTile();

  @override
  State<_RewardedAdTile> createState() => _RewardedAdTileState();
}

class _RewardedAdTileState extends State<_RewardedAdTile> {
  final _rewardService = RewardService();
  bool _isLoading = false;

  @override
  Widget build(BuildContext context) {
    final isAdFree = _rewardService.isAdFree();
    final remainingTime = _rewardService.getRemainingTimeString();
    final cs = Theme.of(context).colorScheme;

    return Padding(
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          // Icon
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: (isAdFree ? _kGreen : _kAmber).withOpacity(0.13),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(
              isAdFree
                  ? Icons.block_rounded
                  : Icons.play_circle_outline_rounded,
              size: 20,
              color: isAdFree ? _kGreen : _kAmber,
            ),
          ),
          const SizedBox(width: 14),

          // Text
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  isAdFree ? 'Ad-Free Active' : 'Watch Ad for Ad-Free',
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 15,
                    color: cs.onSurface,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  isAdFree
                      ? 'Remaining: $remainingTime'
                      : 'Watch a short ad for 1 hour ad-free',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: isAdFree ? _kGreen : cs.onSurface.withOpacity(0.5),
                    fontWeight: isAdFree ? FontWeight.w600 : FontWeight.normal,
                  ),
                ),
              ],
            ),
          ),

          // Button
          const SizedBox(width: 10),
          _isLoading
              ? const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2.5),
                )
              : AnimatedOpacity(
                  opacity: isAdFree ? 0.5 : 1.0,
                  duration: const Duration(milliseconds: 200),
                  child: FilledButton.icon(
                    onPressed: isAdFree ? null : _watchRewardedAd,
                    icon: const Icon(Icons.play_arrow_rounded, size: 16),
                    label: const Text('Watch'),
                    style: FilledButton.styleFrom(
                      backgroundColor: _kAmber,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      textStyle: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                ),
        ],
      ),
    );
  }

  Future<void> _watchRewardedAd() async {
    if (_isLoading) return;
    setState(() => _isLoading = true);

    try {
      await AdService.instance.showRewarded(
        onReward: (reward) {
          setState(() => _isLoading = false);
          Get.snackbar(
            'Reward Earned! 🎉',
            "You've earned 1 hour of ad-free experience!",
            snackPosition: SnackPosition.BOTTOM,
            margin: const EdgeInsets.all(16),
            duration: const Duration(seconds: 3),
            backgroundColor: Colors.green.withOpacity(0.9),
            colorText: Colors.white,
            icon: const Icon(Icons.check_circle, color: Colors.white),
          );
        },
      );

      if (mounted) {
        setState(() => _isLoading = false);
      }
    } catch (e) {
      debugPrint("⚠️ Error showing rewarded ad: $e");
      if (mounted) {
        setState(() => _isLoading = false);
        Get.snackbar(
          'Error',
          'Failed to load ad. Please try again later.',
          snackPosition: SnackPosition.BOTTOM,
          margin: const EdgeInsets.all(16),
          backgroundColor: Colors.red.withOpacity(0.9),
          colorText: Colors.white,
        );
      }
    }
  }
}
