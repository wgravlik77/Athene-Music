import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/motion/motion.dart';
import '../../app/providers.dart';
import '../../core/audio/playback_engine.dart';
import '../../shared/models/music.dart';
import '../../shared/widgets/artwork.dart';
import '../../shared/widgets/common.dart';
import '../../shared/widgets/track_tile.dart';
import '../queue/queue_sheet.dart';
import 'lyrics.dart';
import 'mini_player.dart';
import 'player_controls.dart';

class NowPlayingScreen extends ConsumerStatefulWidget {
  const NowPlayingScreen({super.key});
  @override
  ConsumerState<NowPlayingScreen> createState() => _NowPlayingScreenState();
}

class _NowPlayingScreenState extends ConsumerState<NowPlayingScreen> {
  double _vertical = 0, _horizontal = 0;
  bool _dragging = false, _closing = false;

  void _close() {
    if (_closing) return;
    _closing = true;
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/home');
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final engine = ref.watch(playerProvider);
    final frame = ref.watch(playerFrameProvider).value;
    final track = frame?.track;
    final motion = MidnightMotion.time(context, ref, MidnightMotion.reveal);
    return Scaffold(
      body: Stack(
        fit: StackFit.expand,
        children: [
          if (track != null) const AlbumBackground(),
          SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) {
                if (track == null || frame == null) {
                  return Column(
                    children: [
                      _PlayerHeader(onClose: _close),
                      Expanded(
                        child: EmptyLibraryState(
                          icon: Icons.headphones_rounded,
                          title: 'Nothing playing',
                          message: 'Choose a song from your library.',
                          actionLabel: 'Back',
                          onAction: _close,
                        ),
                      ),
                    ],
                  );
                }
                final textExtra =
                    (MediaQuery.textScalerOf(context).scale(26) - 26).clamp(
                      0.0,
                      85.0,
                    );
                final width = math.min(constraints.maxWidth - 44, 445.0);
                final coverSize = math.min(
                  width,
                  math.max(155.0, constraints.maxHeight - 365 - textExtra),
                );
                return GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onVerticalDragStart: (_) => setState(() => _dragging = true),
                  onVerticalDragUpdate: (details) => setState(
                    () => _vertical = (_vertical + details.delta.dy).clamp(
                      0.0,
                      180.0,
                    ),
                  ),
                  onVerticalDragEnd: (details) {
                    if (_vertical > 94 ||
                        (details.primaryVelocity ?? 0) > 620) {
                      _close();
                    } else {
                      setState(() {
                        _dragging = false;
                        _vertical = 0;
                      });
                    }
                  },
                  onVerticalDragCancel: () => setState(() {
                    _dragging = false;
                    _vertical = 0;
                  }),
                  child: AnimatedSlide(
                    offset: Offset(
                      0,
                      constraints.maxHeight == 0
                          ? 0
                          : _vertical / constraints.maxHeight,
                    ),
                    duration: _dragging ? Duration.zero : motion,
                    curve: MidnightMotion.spring,
                    child: SingleChildScrollView(
                      physics: const ClampingScrollPhysics(),
                      child: Column(
                        children: [
                          _PlayerHeader(
                            onClose: _close,
                            onMenu: () => showTrackMenu(
                              context,
                              ref,
                              track,
                              fromPlayer: true,
                            ),
                          ),
                          const SizedBox(height: 11),
                          Center(
                            child: SizedBox(
                              width: width,
                              child: Column(
                                children: [
                                  GestureDetector(
                                    onHorizontalDragUpdate: (details) =>
                                        setState(
                                          () => _horizontal =
                                              (_horizontal + details.delta.dx)
                                                  .clamp(-90.0, 90.0),
                                        ),
                                    onHorizontalDragEnd: (details) {
                                      final velocity =
                                          details.primaryVelocity ?? 0;
                                      if (_horizontal < -35 ||
                                          velocity < -420) {
                                        unawaited(engine.skipToNext());
                                      }
                                      if (_horizontal > 35 || velocity > 420) {
                                        unawaited(
                                          engine.previous(
                                            restartIfPlaying: false,
                                          ),
                                        );
                                      }
                                      setState(() => _horizontal = 0);
                                    },
                                    onHorizontalDragCancel: () =>
                                        setState(() => _horizontal = 0),
                                    child: AnimatedSlide(
                                      offset: Offset(_horizontal / 640, 0),
                                      duration: _horizontal == 0
                                          ? motion
                                          : Duration.zero,
                                      curve: MidnightMotion.spring,
                                      child: _CoverSwitch(
                                        track: track,
                                        size: coverSize,
                                        direction: frame.direction,
                                        motion: motion,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 22),
                                  MotionReveal(
                                    order: 1,
                                    child: Row(
                                      children: [
                                        Expanded(
                                          child: AnimatedSwitcher(
                                            duration: motion,
                                            layoutBuilder:
                                                (current, previous) => Stack(
                                                  alignment:
                                                      Alignment.centerLeft,
                                                  children: [
                                                    ...previous,
                                                    ?current,
                                                  ],
                                                ),
                                            transitionBuilder:
                                                (child, animation) =>
                                                    FadeTransition(
                                                      opacity: animation,
                                                      child: SlideTransition(
                                                        position: Tween(
                                                          begin: const Offset(
                                                            0,
                                                            .13,
                                                          ),
                                                          end: Offset.zero,
                                                        ).animate(animation),
                                                        child: child,
                                                      ),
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
                                                  ).textTheme.headlineMedium,
                                                  maxLines: 2,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                ),
                                                const SizedBox(height: 5),
                                                Text(
                                                  track.artistLabel,
                                                  style: Theme.of(context)
                                                      .textTheme
                                                      .bodyMedium
                                                      ?.copyWith(
                                                        color: scheme
                                                            .onSurfaceVariant,
                                                      ),
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 7),
                                        AnimatedFavoriteButton(track: track),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(height: 14),
                                  MotionReveal(
                                    order: 2,
                                    child: AnimatedWaveform(
                                      track: track,
                                      engine: engine,
                                    ),
                                  ),
                                  const SizedBox(height: 15),
                                  MotionReveal(
                                    order: 3,
                                    child: PlayerControls(frame: frame),
                                  ),
                                  const SizedBox(height: 12),
                                  MotionReveal(
                                    order: 4,
                                    child: Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.spaceAround,
                                      children: [
                                        IconButton(
                                          tooltip: 'Lyrics',
                                          onPressed: () =>
                                              showLyrics(context, ref, track),
                                          icon: Icon(
                                            Icons.lyrics_outlined,
                                            size: 22,
                                            color: scheme.onSurfaceVariant,
                                          ),
                                        ),
                                        TextButton.icon(
                                          onPressed: () =>
                                              showQueue(context, ref),
                                          icon: const Icon(
                                            Icons.queue_music_rounded,
                                            size: 22,
                                          ),
                                          label: const Text('Queue'),
                                        ),
                                        ValueListenableBuilder<DateTime?>(
                                          valueListenable: engine.sleepDeadline,
                                          builder: (context, deadline, _) =>
                                              IconButton(
                                                tooltip: deadline == null
                                                    ? 'Sleep timer'
                                                    : 'Sleep timer active',
                                                onPressed: () => _showSleep(
                                                  context,
                                                  ref,
                                                  engine,
                                                ),
                                                icon: Icon(
                                                  Icons.bedtime_outlined,
                                                  size: 22,
                                                  color: deadline == null
                                                      ? scheme.onSurfaceVariant
                                                      : scheme.primary,
                                                ),
                                              ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(height: 13),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _PlayerHeader extends StatelessWidget {
  const _PlayerHeader({required this.onClose, this.onMenu});
  final VoidCallback onClose;
  final VoidCallback? onMenu;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 14),
    child: Row(
      children: [
        IconButton(
          tooltip: 'Collapse player',
          onPressed: onClose,
          icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 29),
        ),
        Expanded(
          child: Text(
            'NOW PLAYING',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              letterSpacing: 2.4,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        IconButton(
          tooltip: 'Track options',
          onPressed: onMenu,
          icon: const Icon(Icons.more_horiz_rounded),
        ),
      ],
    ),
  );
}

class _CoverSwitch extends StatelessWidget {
  const _CoverSwitch({
    required this.track,
    required this.size,
    required this.direction,
    required this.motion,
  });
  final Track track;
  final double size;
  final int direction;
  final Duration motion;

  @override
  Widget build(BuildContext context) {
    final cover = AlbumArtwork(
      key: ValueKey(track.id),
      track: track,
      size: size,
      radius: 25,
      full: true,
    );
    if (motion == Duration.zero) return cover;
    return Hero(
      tag: playerArtworkHero,
      transitionOnUserGestures: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(25),
          boxShadow: [
            BoxShadow(
              color: Theme.of(
                context,
              ).colorScheme.shadow.withValues(alpha: .23),
              blurRadius: 34,
              offset: const Offset(0, 14),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(25),
          child: SizedBox.square(
            dimension: size,
            child: AnimatedSwitcher(
              duration: motion,
              switchInCurve: MidnightMotion.curve,
              switchOutCurve: Curves.easeIn,
              transitionBuilder: (child, animation) {
                final incoming = child.key == cover.key;
                final tween = Tween(
                  begin: Offset((incoming ? direction : -direction) * .32, 0),
                  end: Offset.zero,
                );
                return SlideTransition(
                  position: tween.animate(animation),
                  child: FadeTransition(opacity: animation, child: child),
                );
              },
              child: cover,
            ),
          ),
        ),
      ),
    );
  }
}

Future<void> _showSleep(
  BuildContext context,
  WidgetRef ref,
  PlaybackEngine engine,
) => showMotionSheet<void>(
  context,
  ref,
  (context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      const SectionHeading('Sleep timer'),
      if (engine.sleepDeadline.value case final deadline?)
        ListTile(
          leading: const Icon(Icons.close_rounded),
          title: const Text('Cancel timer'),
          subtitle: Text(
            'Pauses at ${TimeOfDay.fromDateTime(deadline).format(context)}',
          ),
          onTap: () {
            engine.startSleepTimer(null);
            Navigator.pop(context);
          },
        ),
      for (final minutes in [15, 30, 45, 60, 90])
        ListTile(
          leading: const Icon(Icons.bedtime_outlined),
          title: Text('$minutes minutes'),
          onTap: () {
            engine.startSleepTimer(Duration(minutes: minutes));
            Navigator.pop(context);
          },
        ),
      const SizedBox(height: 12),
    ],
  ),
);
