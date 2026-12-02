import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/motion/motion.dart';
import '../../app/providers.dart';
import '../../app/runtime.dart';
import '../../core/database/database.dart';
import '../../shared/models/music.dart';
import '../../shared/widgets/artwork.dart';
import '../../shared/widgets/common.dart';
import '../../shared/widgets/track_tile.dart';
import '../playlists/playlist_actions.dart';

class CollectionScreen extends ConsumerWidget {
  const CollectionScreen({super.key, required this.kind, required this.id});
  final CollectionKind kind;
  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (kind == CollectionKind.playlist) {
      final playlistId = int.tryParse(id);
      if (playlistId == null) return const _MissingCollection();
      final data = ref.watch(playlistDetailProvider(playlistId));
      final detail = data.value;
      if (data.isLoading && detail == null) return const LoadingSkeleton();
      if (detail == null) return const _MissingCollection();
      final row = detail.playlist;
      final group = MusicGroup(kind, id, row.title, row.description, [
        for (final entry in detail.entries) ?entry.track,
      ], customArtwork: row.customArtwork);
      return _CollectionBody(
        group: group,
        playlist: row,
        entries: detail.entries,
      );
    }
    final groups = ref.watch(groupsProvider(kind));
    final group = groups.where((group) => group.id == id).firstOrNull;
    if (group == null && ref.watch(tracksProvider).isLoading) {
      return const LoadingSkeleton();
    }
    return group == null
        ? const _MissingCollection()
        : _CollectionBody(group: group);
  }
}

class _CollectionBody extends ConsumerWidget {
  const _CollectionBody({
    required this.group,
    this.playlist,
    this.entries = const [],
  });
  final MusicGroup group;
  final PlaylistRow? playlist;
  final List<({int id, Track? track})> entries;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final engine = ref.read(playerProvider);
    final trackTotal = group.tracks.length;
    final cover = group.cover;
    final year = group.kind == CollectionKind.album
        ? group.tracks
              .map((track) => track.year)
              .where((year) => year > 0)
              .firstOrNull
        : null;
    final coverSize = math.min(226.0, MediaQuery.sizeOf(context).width * .51);
    final availablePositions = <int, int>{};
    var position = 0;
    for (final entry in entries) {
      if (entry.track != null) availablePositions[entry.id] = position++;
    }
    final title = group.title;
    return CustomScrollView(
      key: PageStorageKey(group.key),
      slivers: [
        SliverAppBar(
          pinned: true,
          leading: BackButton(
            onPressed: () =>
                context.canPop() ? context.pop() : context.go('/library'),
          ),
          actions: [
            if (playlist case final row?) _PlaylistMenu(playlist: row),
            const SizedBox(width: 7),
          ],
          expandedHeight: coverSize + 88,
          flexibleSpace: FlexibleSpaceBar(
            stretchModes: const [StretchMode.zoomBackground],
            collapseMode: CollapseMode.parallax,
            background: Stack(
              fit: StackFit.expand,
              children: [
                const AlbumBackground(),
                Padding(
                  padding: const EdgeInsets.only(top: 62, bottom: 17),
                  child: Center(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(25),
                        boxShadow: [
                          BoxShadow(
                            color: Theme.of(
                              context,
                            ).colorScheme.shadow.withValues(alpha: .21),
                            blurRadius: 26,
                            offset: const Offset(0, 12),
                          ),
                        ],
                      ),
                      child: AlbumArtwork(
                        track: cover,
                        customPath: group.customArtwork,
                        seed: group.key,
                        size: coverSize,
                        radius: 24,
                        full: true,
                        heroTag: 'collection:${group.key}',
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(22, 6, 22, 13),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                MotionReveal(
                  order: 1,
                  child: Text(
                    title,
                    style: Theme.of(context).textTheme.headlineLarge,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(height: 9),
                MotionReveal(
                  order: 2,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (group.subtitle.isNotEmpty &&
                          group.kind != CollectionKind.artist)
                        Text(
                          group.subtitle,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(
                                color: Theme.of(
                                  context,
                                ).colorScheme.onSurfaceVariant,
                              ),
                        ),
                      const SizedBox(height: 5),
                      Text(
                        [
                          if (year != null) '$year',
                          trackCount(trackTotal),
                          if (trackTotal > 0) clockLabel(group.duration),
                        ].join('  ·  '),
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 17),
                MotionReveal(
                  order: 3,
                  child: Row(
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: trackTotal == 0
                              ? null
                              : () => engine.playTracks(
                                  group.tracks,
                                  shuffle: false,
                                ),
                          icon: const Icon(Icons.play_arrow_rounded),
                          label: const Text('Play'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: trackTotal == 0
                              ? null
                              : () => engine.playTracks(
                                  group.tracks,
                                  shuffle: true,
                                ),
                          icon: const Icon(Icons.shuffle_rounded, size: 18),
                          label: const Text('Shuffle'),
                        ),
                      ),
                      if (playlist case final row?) ...[
                        const SizedBox(width: 6),
                        IconButton(
                          tooltip: 'Add tracks',
                          onPressed: () =>
                              pickPlaylistTracks(context, ref, row.id),
                          icon: const Icon(Icons.playlist_add_rounded),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 8),
              ],
            ),
          ),
        ),
        if (trackTotal == 0 && entries.isEmpty)
          SliverToBoxAdapter(
            child: EmptyLibraryState(
              icon: group.kind == CollectionKind.favorites
                  ? Icons.favorite_border_rounded
                  : Icons.music_note_rounded,
              title: group.kind == CollectionKind.favorites
                  ? 'No favorites yet'
                  : 'No tracks yet',
              message: playlist != null
                  ? 'Add songs from your library to build this playlist.'
                  : (group.kind == CollectionKind.favorites
                        ? 'Tap the heart on a track to save it here.'
                        : 'Music appears here when it’s available.'),
              actionLabel: playlist != null ? 'Add tracks' : null,
              onAction: playlist == null
                  ? null
                  : () => pickPlaylistTracks(context, ref, playlist!.id),
            ),
          )
        else if (playlist case final row?)
          SliverReorderableList(
            itemCount: entries.length,
            onReorderItem: (old, target) {
              final source = entries[old].id;
              final beforeIndex = target >= old ? target + 1 : target;
              final before = beforeIndex >= entries.length
                  ? null
                  : entries[beforeIndex].id;
              unawaited(
                _edit(
                  context,
                  () => ref
                      .read(repositoryProvider)
                      .reorder(row.id, source, before),
                ),
              );
            },
            itemBuilder: (context, index) {
              final entry = entries[index];
              final track = entry.track;
              final tools = Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  PopupMenuButton<bool>(
                    tooltip: 'Playlist track options',
                    icon: const Icon(Icons.more_vert_rounded, size: 19),
                    onSelected: (remove) {
                      if (remove) {
                        unawaited(
                          _edit(
                            context,
                            () => ref
                                .read(repositoryProvider)
                                .removeEntry(row.id, entry.id),
                          ),
                        );
                      } else if (track != null) {
                        unawaited(showTrackMenu(context, ref, track));
                      }
                    },
                    itemBuilder: (_) => [
                      if (track != null)
                        const PopupMenuItem(
                          value: false,
                          child: Text('Track options'),
                        ),
                      const PopupMenuItem(
                        value: true,
                        child: Text('Remove from playlist'),
                      ),
                    ],
                  ),
                  ReorderableDragStartListener(
                    index: index,
                    child: Tooltip(
                      message: 'Drag to reorder',
                      child: Padding(
                        padding: const EdgeInsets.all(10),
                        child: Icon(
                          Icons.drag_handle_rounded,
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                          size: 20,
                        ),
                      ),
                    ),
                  ),
                ],
              );
              return KeyedSubtree(
                key: ValueKey(entry.id),
                child: _StaggerRow(
                  index: index,
                  child: track == null
                      ? ListTile(
                          contentPadding: const EdgeInsets.only(
                            left: 22,
                            right: 18,
                          ),
                          leading: const Icon(Icons.music_off_rounded),
                          title: const Text('Unavailable track'),
                          trailing: tools,
                        )
                      : TrackTile(
                          track: track,
                          trailing: tools,
                          onPlay: () => engine.playTracks(
                            group.tracks,
                            index: availablePositions[entry.id]!,
                          ),
                        ),
                ),
              );
            },
          )
        else
          SliverList.builder(
            itemCount: trackTotal,
            itemBuilder: (context, index) => _StaggerRow(
              index: index,
              child: TrackTile(
                track: group.tracks[index],
                onPlay: () => engine.playTracks(group.tracks, index: index),
              ),
            ),
          ),
        const SliverToBoxAdapter(child: SizedBox(height: 14)),
      ],
    );
  }
}

Future<void> _edit(
  BuildContext context,
  Future<void> Function() operation,
) async {
  try {
    await operation();
  } catch (error) {
    if (context.mounted) showNotice(context, displayError(error));
  }
}

class _StaggerRow extends StatelessWidget {
  const _StaggerRow({required this.index, required this.child});
  final int index;
  final Widget child;
  @override
  Widget build(BuildContext context) => index < 6
      ? MotionReveal(order: index + 1, distance: 8, child: child)
      : child;
}

class _PlaylistMenu extends ConsumerWidget {
  const _PlaylistMenu({required this.playlist});
  final PlaylistRow playlist;
  @override
  Widget build(BuildContext context, WidgetRef ref) => PopupMenuButton<String>(
    tooltip: 'Playlist options',
    icon: const Icon(Icons.more_horiz_rounded),
    onSelected: (value) {
      switch (value) {
        case 'edit':
          unawaited(editPlaylist(context, ref, playlist: playlist));
        case 'cover':
          unawaited(changePlaylistCover(context, ref, playlist));
        case 'reset':
          unawaited(changePlaylistCover(context, ref, playlist, reset: true));
        case 'export':
          unawaited(exportPlaylist(context, ref, playlist));
        case 'delete':
          unawaited(removePlaylist(context, ref, playlist));
      }
    },
    itemBuilder: (_) => [
      const PopupMenuItem(value: 'edit', child: Text('Edit playlist')),
      const PopupMenuItem(value: 'cover', child: Text('Choose cover')),
      if (playlist.customArtwork != null)
        const PopupMenuItem(value: 'reset', child: Text('Reset cover')),
      const PopupMenuItem(value: 'export', child: Text('Export JSON')),
      const PopupMenuItem(value: 'delete', child: Text('Delete playlist')),
    ],
  );
}

class _MissingCollection extends StatelessWidget {
  const _MissingCollection();
  @override
  Widget build(BuildContext context) => EmptyLibraryState(
    icon: Icons.music_off_rounded,
    title: 'Collection unavailable',
    message:
        'The collection may have been removed or is hidden by a library filter.',
    actionLabel: 'Back to library',
    onAction: () => context.canPop() ? context.pop() : context.go('/library'),
  );
}
