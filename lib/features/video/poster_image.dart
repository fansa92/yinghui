import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../core/theme.dart';
import '../../core/widgets/shimmer_box.dart';

/// A 2:3 movie/series poster. The Emby image URL already carries the
/// api_key query param (see EmbyClient.imageUrl), so no extra headers
/// are needed. Falls back to a movie tile when there is no URL or the
/// image fails to load.
///
/// [heroTag] wraps the poster in a [Hero] so a tapped poster flies into
/// the detail page's poster. Tags must be **unique within the route
/// subtree** (the whole shell is one subtree — all tabs are mounted),
/// so callers pass a namespaced tag (`'video-continue:serverId:id'`,
/// `'video-cat3:serverId:id'`, …) and forward the same tag to the
/// detail page that gets pushed. Never pass a bare item id.
class PosterImage extends StatelessWidget {
  const PosterImage({
    super.key,
    required this.posterUrl,
    this.width = 120,
    this.height = 180,
    this.borderRadius = 12,
    this.fill = false,
    this.heroTag,
  });

  final String? posterUrl;
  final double width;
  final double height;
  final double borderRadius;

  /// When true, fills the parent (e.g. a grid cell or a card's
  /// poster area) instead of using a fixed [width]/[height].
  final bool fill;

  /// Optional Hero tag, unique per list slot. Null/empty = no Hero.
  final String? heroTag;

  @override
  Widget build(BuildContext context) {
    final url = posterUrl;
    final Widget image = url == null || url.isEmpty
        ? _failedTile()
        : ClipRRect(
            borderRadius: BorderRadius.circular(borderRadius),
            child: CachedNetworkImage(
              imageUrl: url,
              width: fill ? null : width,
              height: fill ? null : height,
              fit: BoxFit.cover,
              // Decode at display size (2x DPR), not the server's
              // full-resolution original: a wall of posters otherwise
              // decodes 1000px images into 240px boxes, which is most
              // of the scroll jank and most of the image memory.
              // Only with a known size — fill mode defers to the
              // parent's constraints.
              memCacheWidth: fill
                  ? null
                  : (width * MediaQuery.of(context).devicePixelRatio).round(),
              fadeInDuration: const Duration(milliseconds: 200),
              placeholder: (_, _) => _shimmer(),
              errorWidget: (_, _, _) => _failedTile(),
            ),
          );
    final tag = heroTag;
    if (tag == null || tag.isEmpty) return image;
    return Hero(tag: tag, child: image);
  }

  Widget _shimmer() {
    if (fill) return ShimmerBox(borderRadius: borderRadius);
    return SizedBox(
      width: width,
      height: height,
      child: ShimmerBox(borderRadius: borderRadius),
    );
  }

  Widget _failedTile() {
    if (fill) {
      return SizedBox.expand(
        child: Container(
          color: YingHuiTheme.card,
          child: const Icon(
            Icons.movie,
            size: 40,
            color: YingHuiTheme.primaryGreen,
          ),
        ),
      );
    }
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: YingHuiTheme.card,
        borderRadius: BorderRadius.circular(borderRadius),
      ),
      child: const Icon(
        Icons.movie,
        size: 40,
        color: YingHuiTheme.primaryGreen,
      ),
    );
  }
}