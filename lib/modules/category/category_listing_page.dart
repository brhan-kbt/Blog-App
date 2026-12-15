import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:addis_tips/models/post.dart';
import 'package:addis_tips/widgets/adabtiveBanner.dart';
import 'package:addis_tips/widgets/hero_card.dart';
import 'package:addis_tips/widgets/post_options_sheet.dart';
import 'package:addis_tips/widgets/shimmer_widgets.dart';
import '../../core/state/blog_store.dart';
import '../../widgets/post_tile.dart';
import '../post_detail/post_detail_page.dart';
import '../../widgets/banner_ad_widget.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

class CategoryListingPage extends StatelessWidget {
  final int catId;
  final String title;
  const CategoryListingPage({
    super.key,
    required this.catId,
    required this.title,
  });

  void _openPost(Post post, BlogStore store) {
    store.addView(post.id); // ✅ increment views on backend
    Get.to(() => PostDetailPage(postId: post.id));
  }

  @override
  Widget build(BuildContext context) {
    final store = Get.find<BlogStore>();

    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: Obx(() {
        if (store.isLoadingPosts.value) {
          return ListView(
            children: const [
              HeroCardShimmer(),
              PostTileShimmer(),
              PostTileShimmer(),
              PostTileShimmer(),
              PostTileShimmer(),
              PostTileShimmer(),
            ],
          );
        }

        // Posts are already sorted newest-first by BlogStore.
        final list = store.byCategory(catId);
        if (list.isEmpty) {
          // i want a way to refresh the posts here
          return Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Text("Sorry, something went wrong."),
                const SizedBox(height: 16),
                ElevatedButton(
                  onPressed: () {
                    store.fetchPosts();
                  },
                  child: const Text("Refresh"),
                ),
              ],
            ),
          );
        }

        final top = list.first;
        final rest = list.length > 1 ? list.sublist(1) : const <Post>[];
        // Built lazily: only visible rows (and their banner ads) are created.
        return ListView.builder(
          padding: const EdgeInsets.only(bottom: 24),
          itemCount: rest.length + 1,
          itemBuilder: (context, i) {
            if (i == 0) {
              return HeroCard(
                post: top,
                onTap: () => _openPost(top, store),
                onMore: () => showPostOptionsSheet(context, top),
              );
            }
            final index = i - 1;
            final p = rest[index];
            final tile = PostTile(
              key: ValueKey(p.id),
              post: p,
              onTap: () => _openPost(p, store),
              onMore: () => showPostOptionsSheet(context, p),
            );
            if ((index + 1) % 3 != 0) return tile;
            return Column(
              children: [tile, const AdaptiveBannerAdWidget()],
            );
          },
        );
      }),
      bottomNavigationBar: const SafeArea(child: AdaptiveBannerAdWidget()),
    );
  }
}
