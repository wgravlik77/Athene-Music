import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/motion/motion.dart';
import '../../app/providers.dart';
import '../../app/runtime.dart';
import '../../core/database/database.dart';
import '../../shared/models/music.dart';
import '../../shared/models/preferences.dart';
import '../../shared/widgets/artwork.dart';
import '../../shared/widgets/common.dart';
import '../../shared/widgets/solar_icon.dart';
import '../library/library_state.dart';
import '../playlists/playlist_actions.dart';

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final tracks = ref.watch(tracksProvider);
    final library = tracks.value ?? const <Track>[];
    final recent = ref.watch(groupsProvider(CollectionKind.recent)).single;
    final favorite = ref.watch(groupsProvider(CollectionKind.favorites)).single;
    final albums = ref.watch(groupsProvider(CollectionKind.album));
    final playlists =
        ref.watch(playlistsProvider).value ?? const <PlaylistRow>[];
    final summaries = ref.watch(playlistSummariesProvider).value ?? const {};
    final libraryMap = {for (final track in library) track.id: track};
    final current = ref.watch(playerFrameProvider).value?.track;
    final highlight = current ?? recent.cover ?? library.firstOrNull;
    final hour = DateTime.now().hour;
    final greeting = hour < 12
        ? 'Good morning'
        : (hour < 18 ? 'Good afternoon' : 'Good evening');

    return RefreshIndicator(
      onRefresh: ref.read(libraryStatusProvider.notifier).scan,
      child: CustomScrollView(
        key: const PageStorageKey('home'),
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(22, 12, 16, 6),
              child: Row(
                children: [
                  const MidnightMark(),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Athene',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(
                        context,
                      ).textTheme.labelSmall?.copyWith(letterSpacing: 2.1),
                    ),
                  ),
                  IconButton(
                    tooltip: dark
                        ? 'Switch to light theme'
                        : 'Switch to dark theme',
                    icon: SolarIcon(dark ? 'sun-2' : 'moon', size: 22),
                    onPressed: () async {
                      try {
                        await ref
                            .read(preferencesProvider.notifier)
                            .update(
                              (prefs) => prefs.copyWith(
                                appearance: dark
                                    ? Appearance.light
                                    : Appearance.dark,
                              ),
                            );
                      } catch (error) {
                        if (context.mounted) {
                          showNotice(context, displayError(error));
                        }
                      }
                    },
                  ),
                  IconButton(
                    tooltip: 'Settings',
                    onPressed: () => context.push('/settings'),
                    icon: const SolarIcon('settings', size: 23),
                  ),
                ],
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: AnimatedPageHeader(
              title: greeting,
              subtitle: highlight == null
                  ? 'Your music lives here.'
                  : trackCount(library.length),
            ),
          ),
          if (highlight != null)
            SliverToBoxAdapter(
              child: MotionReveal(
                order: 1,
                child: _ContinueCard(
                  track: highlight,
                  active: current != null,
                  onPlay: () {
                    final engine = ref.read(playerProvider);
                    if (current != null) {
                      context.push('/player');
                    } else {
                      unawaited(engine.playTracks([highlight]));
                    }
                  },
                ),
              ),
            ),
          SliverToBoxAdapter(
            child: MotionReveal(
              order: 2,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(22, 10, 22, 15),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _Shortcut(
                      label: 'Favorites',
                      icon: Icons.favorite_border_rounded,
                      onTap: () => context.push(groupLocation(favorite)),
                    ),
                    _Shortcut(
                      label: 'Recent',
                      icon: Icons.history_rounded,
                      onTap: () => context.push(groupLocation(recent)),
                    ),
                    _Shortcut(
                      label: 'New playlist',
                      icon: Icons.add_rounded,
                      onTap: () => editPlaylist(context, ref),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (tracks.isLoading && library.isEmpty)
            const SliverToBoxAdapter(child: LoadingSkeleton())
          else if (library.isEmpty)
            const SliverToBoxAdapter(child: LibraryEmpty()),
          if (recent.tracks.isNotEmpty) ...[
            SliverToBoxAdapter(
              child: SectionHeading(
                'Recently played',
                action: 'View all',
                onAction: () => context.push(groupLocation(recent)),
              ),
            ),
            SliverToBoxAdapter(
              child: _TrackRail(tracks: recent.tracks.take(12).toList()),
            ),
          ],
          if (favorite.tracks.isNotEmpty) ...[
            SliverToBoxAdapter(
              child: SectionHeading(
                'Favorite tracks',
                action: 'View all',
                onAction: () => context.push(groupLocation(favorite)),
              ),
            ),
            SliverToBoxAdapter(
              child: _TrackRail(tracks: favorite.tracks.take(12).toList()),
            ),
          ],
          if (playlists.isNotEmpty) ...[
            SliverToBoxAdapter(
              child: SectionHeading(
                'Your playlists',
                action: 'New',
                onAction: () => editPlaylist(context, ref),
              ),
            ),
            SliverToBoxAdapter(
              child: _CardRail(
                groups: [
                  for (final row in playlists.take(16))
                    playlistGroup(
                      row,
                      libraryMap[summaries[row.id]?.coverId],
                      count: summaries[row.id]?.count ?? 0,
                    ),
                ],
                playlist: true,
              ),
            ),
          ],
          if (albums.isNotEmpty) ...[
            const SliverToBoxAdapter(child: SectionHeading('Albums')),
            SliverToBoxAdapter(
              child: _CardRail(groups: albums.take(16).toList()),
            ),
          ],
          const SliverToBoxAdapter(child: SizedBox(height: 14)),
        ],
      ),
    );
  }
}

class _Shortcut extends StatelessWidget {
  const _Shortcut({
    required this.label,
    required this.icon,
    required this.onTap,
  });
  final String label;
  final IconData icon;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => ActionChip(
    avatar: Icon(icon, size: 17, color: Theme.of(context).colorScheme.primary),
    label: Text(label),
    onPressed: onTap,
  );
}

class _ContinueCard extends StatelessWidget {
  const _ContinueCard({
    required this.track,
    required this.active,
    required this.onPlay,
  });
  final Track track;
  final bool active;
  final VoidCallback onPlay;
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 4, 22, 13),
      child: PressScale(
        radius: 24,
        onTap: onPlay,
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            border: Border.all(color: scheme.outlineVariant),
            borderRadius: BorderRadius.circular(24),
            color: scheme.surfaceContainer,
          ),
          child: Row(
            children: [
              AlbumArtwork(track: track, size: 76, radius: 15),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      active ? 'CONTINUE LISTENING' : 'START LISTENING',
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      track.title,
                      style: Theme.of(context).textTheme.titleMedium,
                      overflow: TextOverflow.ellipsis,
                      maxLines: 1,
                    ),
                    Text(
                      track.artistLabel,
                      style: Theme.of(context).textTheme.bodySmall,
                      overflow: TextOverflow.ellipsis,
                      maxLines: 1,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: scheme.primary,
                ),
                child: Icon(
                  active ? Icons.expand_less_rounded : Icons.play_arrow_rounded,
                  color: scheme.onPrimary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CardRail extends StatelessWidget {
  const _CardRail({required this.groups, this.playlist = false});
  final List<MusicGroup> groups;
  final bool playlist;
  @override
  Widget build(BuildContext context) => SizedBox(
    height:
        197 +
        ((MediaQuery.textScalerOf(context).scale(16) - 16) * 2).clamp(0, 80),
    child: ListView.separated(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 22),
      itemCount: groups.length,
      separatorBuilder: (_, _) => const SizedBox(width: 14),
      itemBuilder: (context, index) => playlist
          ? PlaylistCard(group: groups[index])
          : AlbumCard(group: groups[index]),
    ),
  );
}

class _TrackRail extends ConsumerWidget {
  const _TrackRail({required this.tracks});
  final List<Track> tracks;
  @override
  Widget build(BuildContext context, WidgetRef ref) => SizedBox(
    height:
        161 +
        ((MediaQuery.textScalerOf(context).scale(16) - 16) * 2).clamp(0, 80),
    child: ListView.separated(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 22),
      itemCount: tracks.length,
      separatorBuilder: (_, _) => const SizedBox(width: 14),
      itemBuilder: (context, index) {
        final track = tracks[index];
        return PressScale(
          onTap: () =>
              ref.read(playerProvider).playTracks(tracks, index: index),
          child: SizedBox(
            width: 108,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AlbumArtwork(track: track, size: 108, radius: 15),
                const SizedBox(height: 7),
                Text(
                  track.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                Text(
                  track.artistLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}
