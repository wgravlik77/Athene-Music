import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/motion/motion.dart';
import '../../app/providers.dart';
import '../models/music.dart';

typedef ArtworkRequest = ({Track track, int size});

final artworkProvider = FutureProvider.autoDispose
    .family<String?, ArtworkRequest>(
      (ref, request) =>
          ref.watch(mediaProvider).artwork(request.track, request.size),
    );

class AlbumArtwork extends ConsumerWidget {
  const AlbumArtwork({
    super.key,
    this.track,
    this.customPath,
    this.seed = 'midnight',
    this.size = 48,
    this.radius = 12,
    this.heroTag,
    this.full = false,
    this.animate = true,
  });

  final Track? track;
  final String? customPath;
  final String seed;
  final double size, radius;
  final Object? heroTag;
  final bool full, animate;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final requestSize = full ? 512 : 128;
    final path =
        customPath ??
        (track == null
            ? null
            : ref
                  .watch(artworkProvider((track: track!, size: requestSize)))
                  .value);
    final pixels = (size * MediaQuery.devicePixelRatioOf(context))
        .round()
        .clamp(48, requestSize);
    final placeholder = RepaintBoundary(
      child: CustomPaint(
        painter: _RecordArt(
          track?.albumId.isNotEmpty == true
              ? track!.albumId
              : (track?.id ?? seed),
          Theme.of(context).colorScheme,
        ),
        size: Size.square(size),
      ),
    );
    final artwork = path == null
        ? placeholder
        : Image.file(
            File(path),
            key: ValueKey(path),
            width: size,
            height: size,
            fit: BoxFit.cover,
            cacheWidth: pixels,
            gaplessPlayback: true,
            excludeFromSemantics: true,
            errorBuilder: (_, _, _) => placeholder,
          );
    final duration = animate
        ? MidnightMotion.time(context, ref, MidnightMotion.reveal)
        : Duration.zero;
    final child = ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox.square(
        dimension: size,
        child: duration == Duration.zero
            ? artwork
            : AnimatedSwitcher(duration: duration, child: artwork),
      ),
    );
    if (heroTag == null || duration == Duration.zero) return child;
    return Hero(
      tag: heroTag!,
      transitionOnUserGestures: true,
      flightShuttleBuilder: (flightContext, animation, direction, from, to) {
        final fromArt = from.widget as Hero;
        final toArt = to.widget as Hero;
        return AnimatedBuilder(
          animation: animation,
          builder: (_, _) {
            final progress = direction == HeroFlightDirection.push
                ? animation.value
                : 1 - animation.value;
            return Stack(
              fit: StackFit.expand,
              children: [
                FittedBox(fit: BoxFit.cover, child: fromArt.child),
                Opacity(
                  opacity: progress.clamp(0.0, 1.0),
                  child: FittedBox(fit: BoxFit.cover, child: toArt.child),
                ),
              ],
            );
          },
        );
      },
      child: child,
    );
  }
}

class _RecordArt extends CustomPainter {
  _RecordArt(this.seed, this.scheme);
  final String seed;
  final ColorScheme scheme;

  @override
  void paint(Canvas canvas, Size size) {
    final variation = seed.codeUnits.fold(
      0,
      (sum, value) => (sum * 31 + value) % 23,
    );
    final foreground = scheme.onSurface;
    final base = scheme.surfaceContainerHigh;
    final tint = Color.lerp(base, foreground, .12 + variation / 180)!;
    final rect = Offset.zero & size;
    final side = size.shortestSide;
    final center = Offset(size.width * .57, size.height * .50);
    final paint = Paint()
      ..shader = ui.Gradient.radial(
        Offset(size.width * .75, size.height * .12),
        side * 1.05,
        [tint, base, scheme.surfaceContainerLow],
        [0, .52, 1],
      );
    canvas.drawRect(rect, paint);
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(-.43);
    canvas.scale(1, .84);
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(.65, side * .004);
    for (var i = 0; i < 13; i++) {
      final radius = side * (.115 + i * .031);
      ring.shader = ui.Gradient.sweep(
        Offset.zero,
        [
          foreground.withValues(alpha: .13),
          foreground.withValues(alpha: .45 - i * .021),
          foreground.withValues(alpha: .045),
          foreground.withValues(alpha: .13),
        ],
        [0, .19, .68, 1],
      );
      canvas.drawCircle(Offset.zero, radius, ring);
    }
    canvas.drawCircle(Offset.zero, side * .075, Paint()..color = base);
    canvas.drawCircle(Offset.zero, side * .013, Paint()..color = foreground);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_RecordArt oldDelegate) =>
      oldDelegate.seed != seed || oldDelegate.scheme != scheme;
}

class AlbumBackground extends StatelessWidget {
  const AlbumBackground({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: RadialGradient(
          center: const Alignment(.42, -.55),
          radius: 1,
          colors: [scheme.surfaceContainer, scheme.surface],
          stops: const [.02, .93],
        ),
      ),
    );
  }
}
