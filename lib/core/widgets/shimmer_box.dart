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
  /// Sweeps per placeholder, deliberately bounded. A loop that never
  /// ends keeps a frame scheduled forever, which (a) never lets the
  /// widget tree settle for a11y/layout passes and (b) reads as a
  /// bug when the image is stuck instead of merely slow: after these
  /// sweeps the block rests as a flat skeleton tile, and a slower
  /// image simply replaces it when it finally arrives.
  static const int _sweeps = 3;
  static const Duration _sweep = Duration(milliseconds: 900);

  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: _sweep,
  );

  int _sweepsLeft = _sweeps;
  bool _resting = false;

  bool _started = false;

  @override
  void initState() {
    super.initState();
    _controller.addStatusListener(_onStatus);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    // Honour "remove animations" (system accessibility setting): with
    // the ticker suppressed, value 0 paints the first frame's gradient
    // and nothing else ever runs. This reads MediaQuery, so it cannot
    // live in initState.
    if (MediaQuery.of(context).disableAnimations) return;
    _controller.forward(from: 0);
  }

  void _onStatus(AnimationStatus status) {
    if (status != AnimationStatus.completed) return;
    if (_sweepsLeft <= 0) {
      setState(() => _resting = true);
      return;
    }
    _sweepsLeft--;
    _controller.forward(from: 0);
  }

  @override
  void dispose() {
    _controller.removeStatusListener(_onStatus);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final base = scheme.surfaceContainerHighest;
    final highlight = scheme.onSurface.withValues(alpha: 0.08);
    final radius = BorderRadius.circular(widget.borderRadius);
    if (_resting) {
      // Out of sweeps: a flat skeleton block beats a shimmer that
      // never resolves. No animation running, so nothing keeps the
      // frame clock alive.
      return DecoratedBox(
        decoration: BoxDecoration(borderRadius: radius, color: base),
      );
    }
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
            borderRadius: radius,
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