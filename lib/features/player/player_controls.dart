import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/motion/motion.dart';
import '../../app/providers.dart';
import '../../core/audio/playback_engine.dart';
import '../../shared/models/music.dart';
import '../../shared/models/preferences.dart';

class PlayerControls extends ConsumerWidget {
  const PlayerControls({super.key, required this.frame});
  final PlayerFrame frame;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final engine = ref.read(playerProvider);
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        _ModeButton(
          tooltip: frame.shuffle ? 'Turn shuffle off' : 'Turn shuffle on',
          icon: Icons.shuffle_rounded,
          active: frame.shuffle,
          onPressed: engine.toggleShuffle,
        ),
        IconButton(
          tooltip: 'Previous track',
          onPressed: engine.previous,
          icon: const Icon(Icons.skip_previous_rounded, size: 33),
        ),
        PlayPauseButton(
          playing: frame.playing,
          loading: frame.loading,
          onPressed: frame.playing ? engine.pause : engine.play,
        ),
        IconButton(
          tooltip: 'Next track',
          onPressed: frame.canAdvance ? engine.skipToNext : null,
          icon: const Icon(Icons.skip_next_rounded, size: 33),
        ),
        _ModeButton(
          tooltip: switch (frame.repeat) {
            RepeatSetting.off => 'Repeat off',
            RepeatSetting.all => 'Repeat all',
            RepeatSetting.one => 'Repeat one',
          },
          icon: frame.repeat == RepeatSetting.one
              ? Icons.repeat_one_rounded
              : Icons.repeat_rounded,
          active: frame.repeat != RepeatSetting.off,
          onPressed: engine.cycleRepeat,
        ),
      ],
    );
  }
}

class _ModeButton extends ConsumerWidget {
  const _ModeButton({
    required this.tooltip,
    required this.icon,
    required this.active,
    required this.onPressed,
  });
  final String tooltip;
  final IconData icon;
  final bool active;
  final Future<void> Function() onPressed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final duration = MidnightMotion.time(context, ref, MidnightMotion.quick);
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      toggled: active,
      child: IconButton(
        tooltip: tooltip,
        onPressed: () {
          unawaited(HapticFeedback.selectionClick());
          unawaited(onPressed());
        },
        icon: AnimatedContainer(
          width: 36,
          height: 36,
          duration: duration,
          curve: MidnightMotion.curve,
          decoration: BoxDecoration(
            color: active ? scheme.surfaceContainerHigh : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
          ),
          child: AnimatedSwitcher(
            duration: duration,
            child: Icon(
              icon,
              key: ValueKey((icon, active)),
              size: 21,
              color: active ? scheme.primary : scheme.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }
}

class PlayPauseButton extends ConsumerWidget {
  const PlayPauseButton({
    super.key,
    required this.playing,
    required this.onPressed,
    this.loading = false,
    this.compact = false,
  });
  final bool playing, loading, compact;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final duration = MidnightMotion.time(context, ref, MidnightMotion.quick);
    final size = compact ? 46.0 : 72.0;
    final scheme = Theme.of(context).colorScheme;
    final foreground = compact ? scheme.onSurface : scheme.onPrimary;
    return Tooltip(
      message: playing ? 'Pause' : 'Play',
      child: Semantics(
        button: true,
        label: playing ? 'Pause' : 'Play',
        child: PressScale(
          scale: .95,
          radius: size / 2,
          onTap: () {
            unawaited(HapticFeedback.selectionClick());
            onPressed();
          },
          child: AnimatedContainer(
            duration: duration,
            width: size,
            height: size,
            decoration: BoxDecoration(
              color: compact ? scheme.surfaceContainerHigh : scheme.primary,
              shape: BoxShape.circle,
              boxShadow: compact
                  ? null
                  : [
                      BoxShadow(
                        color: scheme.primary.withValues(
                          alpha: playing ? .24 : .12,
                        ),
                        blurRadius: playing ? 21 : 13,
                        spreadRadius: -3,
                      ),
                    ],
            ),
            child: Center(
              child: loading
                  ? SizedBox.square(
                      dimension: compact ? 16 : 23,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: foreground,
                      ),
                    )
                  : TweenAnimationBuilder<double>(
                      tween: Tween(end: playing ? 1 : 0),
                      duration: duration,
                      curve: MidnightMotion.curve,
                      builder: (context, progress, _) => CustomPaint(
                        size: Size.square(compact ? 20 : 31),
                        painter: _PlayMorph(progress, foreground),
                      ),
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PlayMorph extends CustomPainter {
  const _PlayMorph(this.progress, this.color);
  final double progress;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    const play = [
      [Offset(.25, .12), Offset(.58, .31), Offset(.58, .69), Offset(.25, .88)],
      [Offset(.58, .31), Offset(.9, .50), Offset(.9, .50), Offset(.58, .69)],
    ];
    const pause = [
      [Offset(.22, .15), Offset(.41, .15), Offset(.41, .85), Offset(.22, .85)],
      [Offset(.59, .15), Offset(.78, .15), Offset(.78, .85), Offset(.59, .85)],
    ];
    final paint = Paint()
      ..color = color
      ..strokeJoin = StrokeJoin.round;
    if (progress == 0) {
      canvas.drawPath(
        Path()
          ..moveTo(size.width * .25, size.height * .12)
          ..lineTo(size.width * .90, size.height * .50)
          ..lineTo(size.width * .25, size.height * .88)
          ..close(),
        paint,
      );
      return;
    }
    for (var i = 0; i < 2; i++) {
      final path = Path();
      for (var point = 0; point < 4; point++) {
        final edge = Offset.lerp(play[i][point], pause[i][point], progress)!;
        final x = edge.dx * size.width, y = edge.dy * size.height;
        if (point == 0) {
          path.moveTo(x, y);
        } else {
          path.lineTo(x, y);
        }
      }
      path.close();
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(_PlayMorph oldDelegate) =>
      progress != oldDelegate.progress || color != oldDelegate.color;
}

class AnimatedWaveform extends ConsumerStatefulWidget {
  const AnimatedWaveform({
    super.key,
    required this.track,
    required this.engine,
  });
  final Track track;
  final PlaybackEngine engine;

  @override
  ConsumerState<AnimatedWaveform> createState() => _AnimatedWaveformState();
}

class _AnimatedWaveformState extends ConsumerState<AnimatedWaveform> {
  late final Stream<Duration> _positions = widget.engine.positions;
  late List<double> _bars = _makeBars();
  double? _drag;

  List<double> _makeBars() {
    final seed = widget.track.id.codeUnits.fold(
      0,
      (sum, item) => (sum * 31 + item) & 0x7fffffff,
    );
    final random = math.Random(seed);
    return List.generate(81, (i) {
      final envelope = .48 + .52 * math.sin(i / 80 * math.pi);
      return (.14 + random.nextDouble() * .86) * envelope;
    }, growable: false);
  }

  @override
  void didUpdateWidget(covariant AnimatedWaveform oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.track.id != widget.track.id) {
      _bars = _makeBars();
      _drag = null;
    }
  }

  void _setDrag(double position, double width) =>
      setState(() => _drag = (position / width).clamp(0.0, 1.0));

  void _commit(Duration duration) {
    if (_drag case final fraction?) {
      unawaited(widget.engine.seek(duration * fraction));
      unawaited(HapticFeedback.selectionClick());
    }
    setState(() => _drag = null);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final duration = MidnightMotion.time(
      context,
      ref,
      const Duration(milliseconds: 125),
    );
    final enabled = TickerMode.valuesOf(context).enabled;
    return StreamBuilder<Duration>(
      stream: enabled ? _positions : null,
      initialData: widget.engine.position,
      builder: (context, snapshot) {
        final total = widget.engine.duration;
        final playing = snapshot.data ?? Duration.zero;
        final fraction = total.inMilliseconds <= 0
            ? 0.0
            : (playing.inMilliseconds / total.inMilliseconds).clamp(0.0, 1.0);
        final progress = _drag ?? fraction;
        final current = _drag == null ? playing : total * progress;
        final seekable = total > Duration.zero;
        const seekStep = Duration(seconds: 5);
        final increased = current + seekStep > total
            ? total
            : current + seekStep;
        final decreased = current < seekStep
            ? Duration.zero
            : current - seekStep;
        String describe(Duration position) =>
            '${clockLabel(position)} / ${clockLabel(total)}';
        return Column(
          children: [
            Semantics(
              label: 'Playback position. Decorative waveform.',
              slider: true,
              value: describe(current),
              increasedValue: seekable ? describe(increased) : null,
              decreasedValue: seekable ? describe(decreased) : null,
              onIncrease: seekable ? () => widget.engine.seek(increased) : null,
              onDecrease: seekable ? () => widget.engine.seek(decreased) : null,
              child: LayoutBuilder(
                builder: (context, constraints) => GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapUp: seekable
                      ? (details) {
                          _setDrag(
                            details.localPosition.dx,
                            constraints.maxWidth,
                          );
                          _commit(total);
                        }
                      : null,
                  onHorizontalDragStart: seekable
                      ? (details) {
                          unawaited(HapticFeedback.selectionClick());
                          _setDrag(
                            details.localPosition.dx,
                            constraints.maxWidth,
                          );
                        }
                      : null,
                  onHorizontalDragUpdate: seekable
                      ? (details) => _setDrag(
                          details.localPosition.dx,
                          constraints.maxWidth,
                        )
                      : null,
                  onHorizontalDragEnd: seekable ? (_) => _commit(total) : null,
                  onHorizontalDragCancel: seekable
                      ? () => setState(() => _drag = null)
                      : null,
                  child: RepaintBoundary(
                    child: TweenAnimationBuilder<double>(
                      tween: Tween(end: progress),
                      duration: _drag != null ? Duration.zero : duration,
                      builder: (_, value, _) => CustomPaint(
                        size: Size(constraints.maxWidth, 44),
                        painter: _WavePainter(
                          _bars,
                          value,
                          scheme.primary,
                          scheme.outline,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            ExcludeSemantics(
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    clockLabel(current),
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  Text(
                    clockLabel(total),
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _WavePainter extends CustomPainter {
  const _WavePainter(this.bars, this.progress, this.played, this.unplayed);
  final List<double> bars;
  final double progress;
  final Color played, unplayed;

  @override
  void paint(Canvas canvas, Size size) {
    final spacing = size.width / bars.length;
    final paint = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = math.min(2.25, spacing * .56);
    for (var i = 0; i < bars.length; i++) {
      final x = spacing * (i + .5);
      final height = 2.4 + bars[i] * 29;
      final active = (x / size.width) <= progress;
      paint.color = active ? played : unplayed;
      canvas.drawLine(
        Offset(x, (size.height - height) / 2),
        Offset(x, (size.height + height) / 2),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_WavePainter oldDelegate) =>
      progress != oldDelegate.progress ||
      bars != oldDelegate.bars ||
      played != oldDelegate.played ||
      unplayed != oldDelegate.unplayed;
}

class AnimatedProgressBar extends ConsumerStatefulWidget {
  const AnimatedProgressBar({super.key, required this.engine});
  final PlaybackEngine engine;
  @override
  ConsumerState<AnimatedProgressBar> createState() =>
      _AnimatedProgressBarState();
}

class _AnimatedProgressBarState extends ConsumerState<AnimatedProgressBar> {
  late final _positions = widget.engine.positions;
  @override
  Widget build(BuildContext context) {
    final duration = MidnightMotion.time(
      context,
      ref,
      const Duration(milliseconds: 120),
    );
    return RepaintBoundary(
      child: StreamBuilder<Duration>(
        stream: TickerMode.valuesOf(context).enabled ? _positions : null,
        initialData: widget.engine.position,
        builder: (context, snapshot) {
          final full = widget.engine.duration.inMilliseconds;
          final ratio = full <= 0
              ? 0.0
              : ((snapshot.data?.inMilliseconds ?? 0) / full).clamp(0.0, 1.0);
          return TweenAnimationBuilder<double>(
            tween: Tween(end: ratio),
            duration: duration,
            builder: (_, value, _) => LinearProgressIndicator(
              value: value,
              minHeight: 2,
              color: Theme.of(context).colorScheme.primary,
              backgroundColor: Theme.of(context).colorScheme.outlineVariant,
              borderRadius: BorderRadius.circular(2),
            ),
          );
        },
      ),
    );
  }
}
