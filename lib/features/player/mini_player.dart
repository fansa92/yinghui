import 'package:flutter/material.dart';

import '../../core/settings.dart';
import '../../core/theme.dart';
import '../../data/repositories/music_repository.dart';
import '../music/cover_image.dart';
import 'now_playing_page.dart';
import 'player_service.dart';

/// Floating mini-player above the navigation bar/rail.
///
/// P2: drives the real [PlayerService] — play/pause, progress from the
/// backend, tap to open the full-screen now-playing page. Hidden when
/// nothing is playing yet. It renders as a floating card: side and
/// bottom margins, rounded corners and elevation, so it sits above the
/// page content and the bottom navigation instead of being pinned
/// edge-to-edge at the bottom. The style settings only change the
/// full-screen page, which is passed [settings] and [musicRepo] for
/// that.
class MiniPlayer extends StatefulWidget {
  const MiniPlayer({
    super.key,
    required this.player,
    this.settings,
    this.musicRepo,
  });

  final PlayerService player;

  /// Optional Settings + music repo, forwarded to the full-screen
  /// now-playing page (player style + Spotify heart). When null the
  /// page falls back to the default style with no heart.
  final SettingsService? settings;
  final MusicRepository? musicRepo;

  @override
  State<MiniPlayer> createState() => _MiniPlayerState();
}

class _MiniPlayerState extends State<MiniPlayer> {
  PlayerService get player => widget.player;

  /// Fraction (0–1) of the scrub bar while the user drags it. Null
  /// when the finger is up, so the live position drives the bar
  /// again. Holding it means the position coming from the player
  /// (which keeps running during the drag) never fights the thumb.
  double? _dragValue;

  Duration get _total =>
      player.duration.inSeconds > 0 ? player.duration : Duration.zero;

  String _format(Duration d) {
    final m = d.inMinutes;
    final s = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  void _seekTo(double value) {
    final total = _total;
    if (total.inSeconds <= 0) return;
    final seconds = (value * total.inSeconds).round().clamp(
      0,
      total.inSeconds,
    );
    player.seek(Duration(seconds: seconds));
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: player,
      builder: (context, _) {
        final track = player.currentTrack;
        if (track == null) return const SizedBox.shrink();
        final duration = player.duration.inSeconds > 0
            ? player.duration
            : Duration(seconds: track.durationSeconds);
        final progress = duration.inSeconds > 0
            ? (player.position.inSeconds / duration.inSeconds).clamp(0.0, 1.0)
            : 0.0;
        // Floating card: side + bottom margins lift it off the page
        // content and the bottom navigation; the card colour comes
        // from the theme (#1A1C22 dark, white light) and the green
        // playback accent is kept. On wide screens the card is
        // capped so it does not stretch edge-to-edge next to the
        // NavigationRail.
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: Card(
                key: const ValueKey('mini-player-card'),
                elevation: 8,
                margin: EdgeInsets.zero,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => NowPlayingPage(
                          player: player,
                          settings: widget.settings,
                          musicRepo: widget.musicRepo,
                        ),
                      ),
                    );
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          children: [
                            CoverImage(coverUrl: track.coverUrl, size: 44),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    track.title,
                                    style: const TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w600,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  Text(
                                    track.artist,
                                    style: const TextStyle(
                                      fontSize: 13,
                                      color: YingHuiTheme.textMuted,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              icon: Icon(
                                player.isPlaying
                                    ? Icons.pause
                                    : Icons.play_arrow,
                                color: YingHuiTheme.primaryGreen,
                              ),
                              onPressed: player.togglePlay,
                            ),
                            IconButton(
                              icon: const Icon(Icons.skip_next),
                              onPressed: player.next,
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        // Scrubbable progress bar: a thin green bar that
                        // doubles as a drag target. A drag only reports
                        // the fraction of the bar width, so the whole
                        // row (not just the 3px strip) is the seek hit-area.
                        LayoutBuilder(
                          builder: (context, box) {
                            final value = _dragValue ?? progress;
                            return GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onHorizontalDragStart: (d) => setState(
                                () => _dragValue =
                                    (d.localPosition.dx / box.maxWidth)
                                        .clamp(0.0, 1.0),
                              ),
                              onHorizontalDragUpdate: (d) => setState(
                                () => _dragValue =
                                    (d.localPosition.dx / box.maxWidth)
                                        .clamp(0.0, 1.0),
                              ),
                              onHorizontalDragEnd: (d) {
                                final target = _dragValue ?? progress;
                                setState(() => _dragValue = null);
                                _seekTo(target);
                              },
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  // Preview the time being scrubbed to, so
                                  // the thumb position is not the only cue.
                                  if (_dragValue != null) ...[                                    Text(
                                      _format(
                                        Duration(
                                          seconds: (_dragValue! *
                                                  duration.inSeconds)
                                              .round(),
                                        ),
                                      ),
                                      style: const TextStyle(
                                        fontSize: 11,
                                        color: YingHuiTheme.textMuted,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                  ],
                                  Stack(
                                    children: [
                                      LinearProgressIndicator(
                                        value: value,
                                        backgroundColor: Theme.of(context)
                                            .colorScheme
                                            .onSurface
                                            .withValues(alpha: 0.12),
                                        color: YingHuiTheme.primaryGreen,
                                        minHeight: 3,
                                        borderRadius:
                                            BorderRadius.circular(2),
                                      ),
                                      if (_dragValue != null)
                                        Positioned(
                                          left:
                                              (box.maxWidth - 10) * value - 5,
                                          top: -3.5,
                                          child: Container(
                                            width: 10,
                                            height: 10,
                                            decoration: const BoxDecoration(
                                              color:
                                                  YingHuiTheme.primaryGreen,
                                              shape: BoxShape.circle,
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                        const SizedBox(height: 2),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
