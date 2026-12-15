import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

/// Network image with a disk cache and size-aware decoding.
///
/// - Images are stored on disk, so they are not downloaded again on every
///   launch or when scrolling back.
/// - Images are decoded at the size they are displayed (not the full
///   original resolution), which cuts memory use and decode time a lot.
class AppNetworkImage extends StatelessWidget {
  final String url;
  final double? width;
  final double? height;
  final BoxFit fit;
  final Widget Function(BuildContext context)? errorBuilder;

  const AppNetworkImage({
    super.key,
    required this.url,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.errorBuilder,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final dpr = MediaQuery.devicePixelRatioOf(context);
        final logicalWidth =
            width ??
            (constraints.hasBoundedWidth
                ? constraints.maxWidth
                : MediaQuery.sizeOf(context).width);
        final cacheWidth = (logicalWidth * dpr).round();

        return CachedNetworkImage(
          imageUrl: url,
          width: width,
          height: height,
          fit: fit,
          memCacheWidth: cacheWidth > 0 ? cacheWidth : null,
          fadeInDuration: const Duration(milliseconds: 150),
          placeholder: (context, _) => Container(
            width: width,
            height: height,
            color: Theme.of(context).colorScheme.surfaceContainerHighest,
          ),
          errorWidget: (context, _, __) =>
              errorBuilder?.call(context) ??
              Container(
                width: width,
                height: height,
                color: Theme.of(context).colorScheme.surfaceContainerHighest,
                child: const Icon(Icons.broken_image_outlined),
              ),
        );
      },
    );
  }
}
