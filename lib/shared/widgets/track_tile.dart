import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/motion/motion.dart';
import '../../app/providers.dart';
import '../../app/runtime.dart';
import '../../features/playlists/playlist_actions.dart';
import '../models/music.dart';
import 'artwork.dart';
import 'common.dart';

class TrackTile extends ConsumerWidget {
  const TrackTile({
    super.key,
    required this.track,
    required this.onPlay,
    this.trailing,
    this.showArtwork = true,
  });
  final Track track;
  final VoidCallback onPlay;
  final Widget? trailing;
  final bool showArtwork;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final state = ref.watch(
      playerFrameProvider.select((value) {
        final frame = value.value;
        final active = frame?.track?.id == track.id;
        return (active: active, playing: active && (frame?.playing ?? false));
      }),
    );
    final time = MidnightMotion.time(context, ref, MidnightMotion.quick);
    return AnimatedContainer(
      duration: time,
      margin: const EdgeInsets.symmetric(horizontal: 14, vertical: 1),
      decoration: BoxDecoration(
        color: state.active
            ? scheme.primary.withValues(alpha: .095)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Material(
        type: MaterialType.transparency,
        borderRadius: BorderRadius.circular(14),
        child: ListTile(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          contentPadding: const EdgeInsets.only(left: 8, right: 4),
          leading: showArtwork
              ? AlbumArtwork(track: track, size: 46, radius: 10, animate: false)
              : null,
          title: Text(
            track.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
              color: state.active ? scheme.primary : scheme.onSurface,
            ),
          ),
          subtitle: Text(
            track.artistLabel,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.bodySmall,
          ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedSwitcher(
                duration: time,
                child: state.active
                    ? EqualizerIndicator(
                        key: const ValueKey('active'),
                        playing: state.playing,
                      )
                    : Text(
                        track.durationMs > 0 ? clockLabel(track.duration) : '',
                        key: const ValueKey('duration'),
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
              ),
              const SizedBox(width: 2),
              trailing ??
                  IconButton(
                    tooltip: 'Track options',
                    visualDensity: VisualDensity.compact,
                    onPressed: () => showTrackMenu(context, ref, track),
                    icon: const Icon(Icons.more_vert_rounded, size: 20),
                  ),
            ],
          ),
          onTap: onPlay,
          onLongPress: () => showTrackMenu(context, ref, track),
        ),
      ),
    );
  }
}

class AnimatedFavoriteButton extends ConsumerWidget {
  const AnimatedFavoriteButton({
    super.key,
    required this.track,
    this.size = 25,
  });
  final Track track;
  final double size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final favorite = ref.watch(
      favoriteIdsProvider.select(
        (value) => value.value?.contains(track.id) ?? false,
      ),
    );
    final duration = MidnightMotion.time(context, ref, MidnightMotion.quick);
    return IconButton(
      tooltip: favorite ? 'Remove favorite' : 'Add favorite',
      onPressed: () => toggleFavorite(context, ref, track),
      icon: AnimatedSwitcher(
        duration: duration,
        transitionBuilder: (child, animation) => ScaleTransition(
          scale: Tween(begin: .72, end: 1.0).animate(
            CurvedAnimation(parent: animation, curve: MidnightMotion.spring),
          ),
          child: FadeTransition(opacity: animation, child: child),
        ),
        child: Icon(
          favorite ? Icons.favorite_rounded : Icons.favorite_border_rounded,
          key: ValueKey(favorite),
          size: size,
          color: Theme.of(context).colorScheme.onSurface,
        ),
      ),
    );
  }
}

Future<void> toggleFavorite(
  BuildContext context,
  WidgetRef ref,
  Track track,
) async {
  unawaited(HapticFeedback.selectionClick());
  try {
    await ref.read(repositoryProvider).toggleFavorite(track.id);
  } catch (error) {
    if (context.mounted) showNotice(context, displayError(error));
  }
}

enum _TrackAction { next, queue, playlist, favorite, album, artist }

Future<void> showTrackMenu(
  BuildContext context,
  WidgetRef ref,
  Track track, {
  bool fromPlayer = false,
}) async {
  final engine = ref.read(playerProvider);
  final favorite =
      ref.read(favoriteIdsProvider).value?.contains(track.id) ?? false;
  final action = await showMotionSheet<_TrackAction>(
    context,
    ref,
    (sheetContext) => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 24),
          leading: AlbumArtwork(track: track),
          title: Text(
            track.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: Text(
            track.artistLabel,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        const SizedBox(height: 7),
        for (final option in [
          (_TrackAction.next, Icons.playlist_play_rounded, 'Play next'),
          (_TrackAction.queue, Icons.queue_music_rounded, 'Add to queue'),
          (
            _TrackAction.playlist,
            Icons.playlist_add_rounded,
            'Add to playlist',
          ),
          (
            _TrackAction.favorite,
            favorite ? Icons.favorite_rounded : Icons.favorite_border_rounded,
            favorite ? 'Remove favorite' : 'Add favorite',
          ),
          (_TrackAction.album, Icons.album_rounded, 'View album'),
          (_TrackAction.artist, Icons.person_outline_rounded, 'View artist'),
        ])
          ListTile(
            leading: Icon(option.$2),
            title: Text(option.$3),
            onTap: () => Navigator.pop(sheetContext, option.$1),
          ),
        const SizedBox(height: 10),
      ],
    ),
  );
  if (!context.mounted || action == null) return;
  switch (action) {
    case _TrackAction.next:
    case _TrackAction.queue:
      final next = action == _TrackAction.next;
      await engine.enqueue(track, next: next);
      if (context.mounted) {
        showNotice(context, next ? 'Added to play next' : 'Added to queue');
      }
    case _TrackAction.playlist:
      await addToPlaylist(context, ref, track);
    case _TrackAction.favorite:
      await toggleFavorite(context, ref, track);
    case _TrackAction.album:
    case _TrackAction.artist:
      final kind = action == _TrackAction.album
          ? CollectionKind.album
          : CollectionKind.artist;
      final target = groupTracks([track], kind).single;
      if (fromPlayer) {
        final router = GoRouter.of(context);
        router.pop();
        router.push(groupLocation(target));
      } else {
        context.push(groupLocation(target));
      }
  }
}

class EqualizerIndicator extends ConsumerStatefulWidget {
  const EqualizerIndicator({super.key, required this.playing});
  final bool playing;
  @override
  ConsumerState<EqualizerIndicator> createState() => _EqualizerIndicatorState();
}

class _EqualizerIndicatorState extends ConsumerState<EqualizerIndicator>
    with SingleTickerProviderStateMixin {
  late final _animation = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 920),
  );

  @override
  void dispose() {
    _animation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final active =
        widget.playing &&
        TickerMode.valuesOf(context).enabled &&
        MidnightMotion.time(context, ref, MidnightMotion.quick) > Duration.zero;
    if (active && !_animation.isAnimating) {
      _animation.repeat();
    } else if (!active && _animation.isAnimating) {
      _animation.stop();
    }
    return Semantics(
      label: widget.playing ? 'Playing' : 'Current track',
      child: RepaintBoundary(
        child: CustomPaint(
          size: const Size(22, 17),
          painter: _EqualizerPainter(
            active ? _animation : null,
            Theme.of(context).colorScheme.primary,
          ),
        ),
      ),
    );
  }
}

class _EqualizerPainter extends CustomPainter {
  _EqualizerPainter(this.animation, this.color) : super(repaint: animation);
  final Animation<double>? animation;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round;
    for (var bar = 0; bar < 3; bar++) {
      final phase = (animation?.value ?? .3) * 2 * math.pi + bar * 1.83;
      final height = 4 + (math.sin(phase) + 1) * 5;
      final x = 5.0 + bar * 5;
      canvas.drawLine(
        Offset(x, size.height - 2),
        Offset(x, size.height - 2 - height),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_EqualizerPainter oldDelegate) =>
      oldDelegate.animation != animation || oldDelegate.color != color;
}
