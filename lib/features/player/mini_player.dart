import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/motion/motion.dart';
import '../../app/providers.dart';
import '../../shared/widgets/artwork.dart';
import 'player_controls.dart';

const playerArtworkHero = 'player-artwork';

class MiniPlayer extends ConsumerStatefulWidget {
  const MiniPlayer({super.key});
  @override
  ConsumerState<MiniPlayer> createState() => _MiniPlayerState();
}

class _MiniPlayerState extends ConsumerState<MiniPlayer> {
  double _offset = 0;
  bool _opening = false;

  Future<void> _open() async {
    if (_opening) return;
    _opening = true;
    try {
      await context.push<void>('/player');
    } finally {
      if (mounted) {
        setState(() {
          _opening = false;
          _offset = 0;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final engine = ref.watch(playerProvider);
    final frame = ref.watch(playerFrameProvider).value;
    final track = frame?.track;
    final duration = MidnightMotion.time(context, ref, MidnightMotion.quick);
    if (frame == null || track == null) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 2, 12, 4),
      child: GestureDetector(
        onVerticalDragUpdate: (details) => setState(
          () => _offset = (_offset + details.delta.dy * .56).clamp(-35, 0),
        ),
        onVerticalDragEnd: (details) {
          if (_offset < -15 || (details.primaryVelocity ?? 0) < -340) {
            _open();
          } else {
            setState(() => _offset = 0);
          }
        },
        onVerticalDragCancel: () => setState(() => _offset = 0),
        child: Transform.translate(
          offset: Offset(0, _offset),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: scheme.surfaceContainer,
              border: Border.all(color: scheme.outlineVariant),
              borderRadius: BorderRadius.circular(19),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 6, 8, 5),
                  child: Row(
                    children: [
                      Expanded(
                        child: PressScale(
                          onTap: _open,
                          radius: 12,
                          child: Row(
                            children: [
                              AlbumArtwork(
                                track: track,
                                size: 46,
                                radius: 10,
                                heroTag: playerArtworkHero,
                              ),
                              const SizedBox(width: 11),
                              Expanded(
                                child: AnimatedSwitcher(
                                  duration: duration,
                                  layoutBuilder: (current, old) => Stack(
                                    alignment: Alignment.centerLeft,
                                    children: [...old, ?current],
                                  ),
                                  child: Column(
                                    key: ValueKey(track.id),
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        track.title,
                                        style: Theme.of(
                                          context,
                                        ).textTheme.titleMedium,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      Text(
                                        track.artistLabel,
                                        style: Theme.of(
                                          context,
                                        ).textTheme.bodySmall,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Next track',
                        icon: const Icon(Icons.skip_next_rounded, size: 24),
                        onPressed: frame.canAdvance ? engine.skipToNext : null,
                      ),
                      PlayPauseButton(
                        compact: true,
                        playing: frame.playing,
                        loading: frame.loading,
                        onPressed: frame.playing ? engine.pause : engine.play,
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 0, 14, 1),
                  child: ExcludeSemantics(
                    child: AnimatedProgressBar(engine: engine),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
