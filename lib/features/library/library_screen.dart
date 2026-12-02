import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/motion/motion.dart';
import '../../app/providers.dart';
import '../../core/database/database.dart';
import '../../shared/models/music.dart';
import '../../shared/widgets/common.dart';
import '../../shared/widgets/track_tile.dart';
import '../playlists/playlist_actions.dart';
import 'library_state.dart';

enum _Tab { songs, albums, artists, playlists, folders }

class LibraryScreen extends ConsumerStatefulWidget {
  const LibraryScreen({super.key});
  @override
  ConsumerState<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends ConsumerState<LibraryScreen> {
  _Tab _tab = _Tab.songs;
  TrackSort _sort = TrackSort.title;
  String? _genre;
  bool _grid = true;

  void _showSort(List<String> genres) {
    showMotionSheet<void>(
      context,
      ref,
      (context) => StatefulBuilder(
        builder: (context, setSheetState) {
          return SizedBox(
            height: math.min(470, MediaQuery.sizeOf(context).height * .65),
            child: ListView(
              padding: const EdgeInsets.only(bottom: 10),
              children: [
                const SectionHeading('Sort and filter'),
                for (final sort in TrackSort.values)
                  ListTile(
                    title: Text(switch (sort) {
                      TrackSort.title => 'Title A–Z',
                      TrackSort.artist => 'Artist A–Z',
                      TrackSort.album => 'Album A–Z',
                      TrackSort.newest => 'Recently added',
                      TrackSort.duration => 'Longest first',
                    }),
                    trailing: _sort == sort
                        ? Icon(
                            Icons.check_rounded,
                            color: Theme.of(context).colorScheme.primary,
                          )
                        : null,
                    onTap: () {
                      setState(() => _sort = sort);
                      setSheetState(() {});
                    },
                  ),
                if (genres.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(22, 12, 22, 10),
                    child: DropdownButtonFormField<String>(
                      isExpanded: true,
                      initialValue: _genre ?? '',
                      decoration: const InputDecoration(labelText: 'Genre'),
                      items: [
                        const DropdownMenuItem(
                          value: '',
                          child: Text('All genres'),
                        ),
                        for (final genre in genres)
                          DropdownMenuItem(
                            value: genre,
                            child: Text(genre, overflow: TextOverflow.ellipsis),
                          ),
                      ],
                      onChanged: (value) =>
                          setState(() => _genre = value == '' ? null : value),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final all = ref.watch(tracksProvider);
    final library = all.value ?? const <Track>[];
    final controller = ref.read(libraryStatusProvider.notifier);
    final genres =
        library
            .map((track) => track.genre)
            .where((genre) => genre.isNotEmpty)
            .toSet()
            .toList()
          ..sort();
    final rows = _tab == _Tab.songs
        ? ref.watch(tracksQueryProvider((text: '', sort: _sort, genre: _genre)))
        : all;
    final engine = ref.read(playerProvider);
    final duration = MidnightMotion.time(context, ref, MidnightMotion.quick);
    final list = _tab == _Tab.playlists
        ? ref.watch(playlistsProvider).value ?? const <PlaylistRow>[]
        : const <PlaylistRow>[];
    final summaries = _tab == _Tab.playlists
        ? ref.watch(playlistSummariesProvider).value ?? const {}
        : const {};
    final libraryMap = _tab == _Tab.playlists
        ? {for (final track in library) track.id: track}
        : const <String, Track>{};
    final groups = switch (_tab) {
      _Tab.albums => ref.watch(groupsProvider(CollectionKind.album)),
      _Tab.artists => ref.watch(groupsProvider(CollectionKind.artist)),
      _Tab.folders => ref.watch(groupsProvider(CollectionKind.folder)),
      _Tab.playlists => [
        for (final playlist in list)
          playlistGroup(
            playlist,
            libraryMap[summaries[playlist.id]?.coverId],
            count: summaries[playlist.id]?.count ?? 0,
          ),
      ],
      _Tab.songs => const <MusicGroup>[],
    };
    final tracks = rows.value ?? const <Track>[];

    return RefreshIndicator(
      onRefresh: controller.scan,
      child: CustomScrollView(
        key: PageStorageKey('library-${_tab.name}'),
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverToBoxAdapter(
            child: AnimatedPageHeader(
              title: 'Library',
              subtitle: trackCount(library.length),
              trailing: PopupMenuButton<String>(
                tooltip: 'Library options',
                icon: const Icon(Icons.more_horiz_rounded),
                onSelected: (value) {
                  switch (value) {
                    case 'scan':
                      unawaited(controller.scan());
                    case 'import':
                      unawaited(importMusic(context, ref));
                    case 'settings':
                      context.push('/settings');
                  }
                },
                itemBuilder: (context) => [
                  if (ref.read(mediaProvider).scansDevice)
                    const PopupMenuItem(
                      value: 'scan',
                      child: Text('Rescan library'),
                    ),
                  const PopupMenuItem(
                    value: 'import',
                    child: Text('Import audio files'),
                  ),
                  const PopupMenuItem(
                    value: 'settings',
                    child: Text('Settings'),
                  ),
                ],
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: SizedBox(
              height: 46,
              child: ListView(
                padding: const EdgeInsets.symmetric(horizontal: 22),
                scrollDirection: Axis.horizontal,
                children: [
                  for (final tab in _Tab.values)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: Text(
                          '${tab.name[0].toUpperCase()}${tab.name.substring(1)}',
                        ),
                        selected: tab == _tab,
                        showCheckmark: false,
                        labelStyle: TextStyle(
                          color: tab == _tab
                              ? Theme.of(context).colorScheme.onPrimary
                              : Theme.of(context).colorScheme.onSurface,
                        ),
                        onSelected: (_) => setState(() => _tab = tab),
                      ),
                    ),
                ],
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(22, 5, 16, 3),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      _tab == _Tab.songs
                          ? (_genre ?? trackCount(tracks.length))
                          : '${groups.length} ${groups.length == 1 ? _tab.name.substring(0, _tab.name.length - 1) : _tab.name}',
                      style: Theme.of(context).textTheme.bodySmall,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (_tab == _Tab.songs)
                    IconButton(
                      tooltip: 'Sort and filter',
                      onPressed: () => _showSort(genres),
                      icon: const Icon(Icons.tune_rounded, size: 21),
                    ),
                  if (_tab == _Tab.albums || _tab == _Tab.playlists)
                    IconButton(
                      tooltip: _grid ? 'List view' : 'Grid view',
                      onPressed: () => setState(() => _grid = !_grid),
                      icon: AnimatedSwitcher(
                        duration: duration,
                        child: Icon(
                          _grid
                              ? Icons.view_list_rounded
                              : Icons.grid_view_rounded,
                          key: ValueKey(_grid),
                          size: 21,
                        ),
                      ),
                    ),
                  if (_tab == _Tab.playlists) ...[
                    IconButton(
                      tooltip: 'Import playlist',
                      onPressed: () => importPlaylist(context, ref),
                      icon: const Icon(Icons.file_open_outlined, size: 21),
                    ),
                    IconButton(
                      tooltip: 'New playlist',
                      onPressed: () => editPlaylist(context, ref),
                      icon: const Icon(Icons.add_rounded),
                    ),
                  ],
                  const SizedBox(height: 43),
                ],
              ),
            ),
          ),
          if (rows.isLoading && library.isEmpty)
            const SliverToBoxAdapter(child: LoadingSkeleton())
          else if (_tab == _Tab.playlists && groups.isEmpty)
            SliverToBoxAdapter(
              child: EmptyLibraryState(
                icon: Icons.queue_music_rounded,
                title: 'Make a playlist',
                message:
                    'Save your own listening order and come back to it anytime.',
                actionLabel: 'New playlist',
                onAction: () => editPlaylist(context, ref),
              ),
            )
          else if (library.isEmpty)
            const SliverToBoxAdapter(child: LibraryEmpty())
          else if (_tab == _Tab.songs && tracks.isEmpty)
            SliverToBoxAdapter(
              child: EmptyLibraryState(
                icon: Icons.filter_alt_off_outlined,
                title: 'No tracks in this genre',
                message: 'Choose another genre to see more music.',
                actionLabel: 'Clear filter',
                onAction: () => setState(() => _genre = null),
              ),
            )
          else if (_tab == _Tab.songs)
            SliverList.builder(
              itemCount: tracks.length,
              itemBuilder: (context, index) => TrackTile(
                key: ValueKey(tracks[index].id),
                track: tracks[index],
                onPlay: () => engine.playTracks(tracks, index: index),
              ),
            )
          else if (_grid && (_tab == _Tab.albums || _tab == _Tab.playlists))
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 6),
              sliver: SliverLayoutBuilder(
                builder: (context, constraints) {
                  final columns = math.max(
                    2,
                    (constraints.crossAxisExtent / 170).floor(),
                  );
                  final width =
                      (constraints.crossAxisExtent - (columns - 1) * 14) /
                      columns;
                  final extension =
                      ((MediaQuery.textScalerOf(context).scale(16) - 16) * 2)
                          .clamp(0.0, 90.0);
                  return SliverGrid.builder(
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: columns,
                      crossAxisSpacing: 14,
                      mainAxisSpacing: 16,
                      mainAxisExtent: width + 52 + extension,
                    ),
                    itemCount: groups.length,
                    itemBuilder: (context, index) => _tab == _Tab.playlists
                        ? PlaylistCard(group: groups[index], width: width)
                        : AlbumCard(group: groups[index], width: width),
                  );
                },
              ),
            )
          else
            SliverList.builder(
              itemCount: groups.length,
              itemBuilder: (context, index) => GroupTile(group: groups[index]),
            ),
          const SliverToBoxAdapter(child: SizedBox(height: 10)),
        ],
      ),
    );
  }
}
