import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/motion/motion.dart';
import '../models/music.dart';
import 'artwork.dart';

class MidnightMark extends StatelessWidget {
  const MidnightMark({super.key, this.size = 36});
  final double size;
  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.primary,
      borderRadius: BorderRadius.circular(size * .29),
    ),
    child: Icon(
      Icons.graphic_eq_rounded,
      color: Theme.of(context).colorScheme.onPrimary,
      size: size * .58,
    ),
  );
}

class AnimatedPageHeader extends StatelessWidget {
  const AnimatedPageHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.trailing,
  });
  final String title;
  final String? subtitle;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) => MotionReveal(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(22, 16, 18, 16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: Theme.of(context).textTheme.headlineLarge),
                if (subtitle != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    subtitle!,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (trailing != null) ...[const SizedBox(width: 12), trailing!],
        ],
      ),
    ),
  );
}

class SectionHeading extends StatelessWidget {
  const SectionHeading(this.title, {super.key, this.action, this.onAction});
  final String title;
  final String? action;
  final VoidCallback? onAction;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(22, 8, 14, 10),
    child: Row(
      children: [
        Expanded(
          child: Text(title, style: Theme.of(context).textTheme.titleLarge),
        ),
        if (action != null)
          TextButton(onPressed: onAction, child: Text(action!)),
      ],
    ),
  );
}

class EmptyLibraryState extends StatelessWidget {
  const EmptyLibraryState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.actionLabel,
    this.onAction,
    this.secondaryLabel,
    this.onSecondary,
  });
  final IconData icon;
  final String title, message;
  final String? actionLabel, secondaryLabel;
  final VoidCallback? onAction, onSecondary;

  @override
  Widget build(BuildContext context) => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 410),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 30),
        child: MotionReveal(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                height: 58,
                width: 58,
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surfaceContainer,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: Theme.of(context).colorScheme.outlineVariant,
                  ),
                ),
                child: Icon(
                  icon,
                  color: Theme.of(context).colorScheme.primary,
                  size: 27,
                ),
              ),
              const SizedBox(height: 20),
              Text(
                title,
                style: Theme.of(context).textTheme.titleLarge,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 9),
              Text(
                message,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
                textAlign: TextAlign.center,
              ),
              if (actionLabel != null) ...[
                const SizedBox(height: 17),
                FilledButton(onPressed: onAction, child: Text(actionLabel!)),
              ],
              if (secondaryLabel != null)
                TextButton(
                  onPressed: onSecondary,
                  child: Text(secondaryLabel!),
                ),
            ],
          ),
        ),
      ),
    ),
  );
}

class LoadingSkeleton extends ConsumerWidget {
  const LoadingSkeleton({super.key, this.rows = 5});
  final int rows;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final animate =
        MidnightMotion.time(context, ref, MidnightMotion.reveal) >
        Duration.zero;
    return Semantics(
      label: 'Loading music',
      child: ExcludeSemantics(
        child: Column(
          children: [
            for (var i = 0; i < rows; i++)
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 22,
                  vertical: 9,
                ),
                child: TweenAnimationBuilder<double>(
                  duration: animate
                      ? Duration(milliseconds: 280 + i * 65)
                      : Duration.zero,
                  tween: Tween(begin: 0, end: 1),
                  curve: Curves.easeOut,
                  child: Row(
                    children: [
                      const _SkeletonBlock(width: 48, height: 48),
                      const SizedBox(width: 14),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _SkeletonBlock(width: 108 + (i % 3) * 26, height: 11),
                          const SizedBox(height: 8),
                          _SkeletonBlock(width: 66 + (i % 2) * 16, height: 8),
                        ],
                      ),
                    ],
                  ),
                  builder: (context, value, child) =>
                      Opacity(opacity: .25 + value * .75, child: child),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _SkeletonBlock extends StatelessWidget {
  const _SkeletonBlock({required this.width, required this.height});
  final double width, height;
  @override
  Widget build(BuildContext context) => Container(
    width: width,
    height: height,
    decoration: BoxDecoration(
      gradient: LinearGradient(
        colors: [
          Theme.of(context).colorScheme.surfaceContainer,
          Theme.of(context).colorScheme.surfaceContainerHigh,
        ],
      ),
      borderRadius: BorderRadius.circular(10),
    ),
  );
}

String groupLocation(MusicGroup group) =>
    '/collection/${group.kind.name}/${Uri.encodeComponent(group.id)}';

class AlbumCard extends StatelessWidget {
  const AlbumCard({
    super.key,
    required this.group,
    this.width = 144,
    this.hero = true,
  });
  final MusicGroup group;
  final double width;
  final bool hero;

  @override
  Widget build(BuildContext context) => PressScale(
    onTap: () => context.push(groupLocation(group)),
    child: SizedBox(
      width: width,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AlbumArtwork(
            track: group.cover,
            customPath: group.customArtwork,
            seed: group.key,
            size: width,
            radius: 18,
            heroTag: hero ? 'collection:${group.key}' : null,
          ),
          const SizedBox(height: 9),
          Text(
            group.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          if (group.subtitle.isNotEmpty)
            Text(
              group.subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall,
            ),
        ],
      ),
    ),
  );
}

class PlaylistCard extends StatelessWidget {
  const PlaylistCard({super.key, required this.group, this.width = 144});
  final MusicGroup group;
  final double width;
  @override
  Widget build(BuildContext context) => AlbumCard(group: group, width: width);
}

class GroupTile extends StatelessWidget {
  const GroupTile({super.key, required this.group});
  final MusicGroup group;
  @override
  Widget build(BuildContext context) => ListTile(
    contentPadding: const EdgeInsets.symmetric(horizontal: 22, vertical: 4),
    leading: AlbumArtwork(
      track: group.cover,
      customPath: group.customArtwork,
      seed: group.key,
      heroTag: 'collection:${group.key}',
    ),
    title: Text(group.title, maxLines: 1, overflow: TextOverflow.ellipsis),
    subtitle: Text(
      group.subtitle.isEmpty ? trackCount(group.tracks.length) : group.subtitle,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: Theme.of(context).textTheme.bodySmall,
    ),
    trailing: const Icon(Icons.chevron_right_rounded),
    onTap: () => context.push(groupLocation(group)),
  );
}

void showNotice(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
    );
}
