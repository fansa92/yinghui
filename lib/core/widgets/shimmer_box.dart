import 'package:flutter/material.dart';

/// A shimmering placeholder block for images that are still decoding.
///
/// Deliberately dependency-free: one repeating gradient sweep over a
/// rounded box, painted in the theme's surface-container colours, so it
/// reads correctly in the dark and light themes and under any seed
/// colour the user picks. Used by [PosterImage]/[CoverImage] instead of
/// the old flat icon tile, so a wall of covers looks alive while it
/// loads instead of flashing green icons.
class ShimmerBox extends StatefulWidget {
  const ShimmerBox({super.key, this.borderRadius = 12});

  final double borderRadius;

  @override
  State<ShimmerBox> createState() => _ShimmerBoxState();
}

class _ShimmerBoxState extends State<ShimmerBox>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final base = scheme.surfaceContainerHighest;
    final highlight = scheme.onSurface.withValues(alpha: 0.08);
    // ListenableBuilder, not AnimatedBuilder: the `listenable` name on
    // AnimatedBuilder only exists on recent SDKs, and this widget is
    // deliberately buildable on the CI's pinned channel.
    return ListenableBuilder(
      listenable: _controller,
      builder: (context, _) {
        // Sweep -1..1 so the highlight crosses the whole box.
        final t = _controller.value * 2 - 1;
        return DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(widget.borderRadius),
            gradient: LinearGradient(
              begin: Alignment(t - 0.5, 0),
              end: Alignment(t + 0.5, 0),
              colors: [base, highlight, base],
              stops: const [0.0, 0.5, 1.0],
            ),
          ),
        );
      },
    );
  }
}