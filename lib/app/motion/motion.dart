import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/models/preferences.dart';
import '../providers.dart';

abstract final class MidnightMotion {
  static const curve = Curves.easeOutCubic;
  static const spring = Cubic(.22, 1.24, .36, 1);
  static const quick = Duration(milliseconds: 160);
  static const reveal = Duration(milliseconds: 360);
  static const player = Duration(milliseconds: 480);

  static Duration time(BuildContext context, WidgetRef ref, Duration value) {
    final motion = ref.watch(preferencesProvider.select((p) => p.motion));
    if (MediaQuery.disableAnimationsOf(context) || motion == MotionLevel.off) {
      return Duration.zero;
    }
    if (motion == MotionLevel.soft) return value * .55;
    return value;
  }
}

class PressScale extends ConsumerStatefulWidget {
  const PressScale({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.radius = 20,
    this.scale = .965,
  });
  final Widget child;
  final VoidCallback? onTap, onLongPress;
  final double radius, scale;

  @override
  ConsumerState<PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends ConsumerState<PressScale> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final duration = MidnightMotion.time(context, ref, MidnightMotion.quick);
    return AnimatedScale(
      scale: _pressed && duration > Duration.zero ? widget.scale : 1,
      duration: duration,
      curve: _pressed ? Curves.easeOut : MidnightMotion.spring,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(widget.radius),
          onTap: widget.onTap,
          onLongPress: widget.onLongPress,
          onHighlightChanged: (pressed) {
            if (mounted && pressed != _pressed) {
              setState(() => _pressed = pressed);
            }
          },
          child: widget.child,
        ),
      ),
    );
  }
}

class MotionReveal extends ConsumerWidget {
  const MotionReveal({
    super.key,
    required this.child,
    this.order = 0,
    this.distance = 12,
  });
  final Widget child;
  final int order;
  final double distance;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final duration = MidnightMotion.time(context, ref, MidnightMotion.reveal);
    if (duration == Duration.zero) return child;
    final delay = (order * .13).clamp(0.0, .44);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: duration,
      curve: Interval(delay, 1, curve: MidnightMotion.curve),
      child: child,
      builder: (context, value, child) => Opacity(
        opacity: value,
        child: Transform.translate(
          offset: Offset(0, distance * (1 - value)),
          child: child,
        ),
      ),
    );
  }
}

Future<T?> showMotionSheet<T>(
  BuildContext context,
  WidgetRef ref,
  WidgetBuilder builder, {
  bool useRootNavigator = true,
}) {
  final show = MidnightMotion.time(
    context,
    ref,
    const Duration(milliseconds: 390),
  );
  return showModalBottomSheet<T>(
    context: context,
    useRootNavigator: useRootNavigator,
    useSafeArea: true,
    isScrollControlled: true,
    showDragHandle: true,
    sheetAnimationStyle: AnimationStyle(
      duration: show,
      reverseDuration: show * .75,
      curve: MidnightMotion.spring,
    ),
    builder: (context) => SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: builder(context),
      ),
    ),
  );
}
