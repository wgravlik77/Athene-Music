import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

class SolarIcon extends StatelessWidget {
  const SolarIcon(this.name, {super.key, this.size = 24, this.color});

  final String name;
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final foreground =
        color ??
        IconTheme.of(context).color ??
        Theme.of(context).colorScheme.onSurface;
    return SvgPicture.asset(
      'assets/icons/$name-linear.svg',
      width: size,
      height: size,
      colorFilter: ColorFilter.mode(foreground, BlendMode.srcIn),
      excludeFromSemantics: true,
    );
  }
}
