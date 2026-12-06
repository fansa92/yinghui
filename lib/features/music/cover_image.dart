import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../core/theme.dart';
import '../../core/widgets/shimmer_box.dart';

/// Album/track cover. The URL already carries Subsonic auth in its
/// query string (see SubsonicClient.coverArtUrl), so no extra headers
/// are needed. Falls back to a music-note tile when there is no URL or
/// the image fails to load.
///
/// [heroTag] wraps the cover in a [Hero] so a tapped cover flies into
/// the album detail page. Tags must be **unique within the route
/// subtree** (the shell mounts all tabs in one subtree), so callers
/// pass namespaced tags (`'home-recent-album:serverId:id'`,
/// `'music-browse-album:serverId:id'`, …) and forward the same tag to
/// the detail page. Small inline covers (mini-player, queue rows,
/// search results) should leave it null — a flight for a 48px icon
/// adds motion without meaning.
class CoverImage extends StatelessWidget {
  const CoverImage({
    super.key,
    required this.coverUrl,
    this.size = 48,
    this.borderRadius = 12,
    this.iconSize = 24,
    this.fill = false,
    this.heroTag,
  });

  final String? coverUrl;
  final double size;
  final double borderRadius;
  final double iconSize;

  /// When true, fills the parent (e.g. a grid cell) instead of using a
  /// fixed [size].
  final bool fill;

  /// Optional Hero tag, unique per list slot. Null/empty = no Hero.
  final String? heroTag;

  @override
  Widget build(BuildContext context) {
    final url = coverUrl;
    final Widget image = url == null || url.isEmpty
        ? _placeholder()
        : ClipRRect(
            borderRadius: BorderRadius.circular(borderRadius),
            child: CachedNetworkImage(
              imageUrl: url,
              width: fill ? null : size,
              height: fill ? null : size,
              fit: BoxFit.cover,
              // Decode at display size (2x DPR) rather than the server's
              // full-resolution original — the library otherwise decodes
              // everything at natural size, which is pure scroll jank and
              // image memory. Only applied when the size is known (fill
              // mode defers to the parent's constraints).
              memCacheWidth: fill
                  ? null
                  : (size * MediaQuery.of(context).devicePixelRatio).round(),
              fadeInDuration: const Duration(milliseconds: 200),
              placeholder: (_, _) => _shimmer(),
              errorWidget: (_, _, _) => _placeholder(),
            ),
          );
    final tag = heroTag;
    if (tag == null || tag.isEmpty) return image;
    return Hero(tag: tag, child: image);
  }

  Widget _shimmer() {
    if (fill) return const ShimmerBox();
    return SizedBox(
      width: size,
      height: size,
      child: ShimmerBox(borderRadius: borderRadius),
    );
  }

  Widget _placeholder() {
    final tile = Container(
      width: fill ? null : size,
      height: fill ? null : size,
      decoration: BoxDecoration(
        color: YingHuiTheme.primaryGreen.withValues(alpha: 0.25),
        borderRadius: BorderRadius.circular(borderRadius),
      ),
      child: Icon(
        Icons.music_note,
        size: iconSize,
        color: YingHuiTheme.primaryGreen,
      ),
    );
    return fill ? SizedBox.expand(child: tile) : tile;
  }
}