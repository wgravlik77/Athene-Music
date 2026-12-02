import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/motion/motion.dart';
import '../../app/providers.dart';
import '../../core/database/database.dart';
import '../../shared/models/music.dart';
import '../../shared/widgets/common.dart';
import '../../shared/widgets/track_tile.dart';

class SearchScreen extends ConsumerStatefulWidget {
  const SearchScreen({super.key});
  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends ConsumerState<SearchScreen> {
  final _controller = TextEditingController();
  final _focus = FocusNode();
  Timer? _debounce;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _focus.addListener(_focusChanged);
  }

  void _focusChanged() => setState(() {});

  void _changed(String value) {
    _debounce?.cancel();
    if (value.trim().isEmpty) {
      setState(() => _query = '');
    } else {
      _debounce = Timer(
        const Duration(milliseconds: 220),
        () => setState(() => _query = value.trim().toLowerCase()),
      );
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _focus.removeListener(_focusChanged);
    _focus.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final engine = ref.read(playerProvider);
    final query = _query;
    final results = query.isEmpty
        ? null
        : ref.watch(
            tracksQueryProvider((
              text: query,
              sort: TrackSort.title,
              genre: null,
            )),
          );
    final tracks = results?.value ?? const <Track>[];
    final terms = query.split(RegExp(r'\s+'));
    bool matches(String text) => terms.every(text.toLowerCase().contains);
    final albums = query.isEmpty
        ? const <MusicGroup>[]
        : ref
              .watch(groupsProvider(CollectionKind.album))
              .where((group) => matches('${group.title} ${group.subtitle}'))
              .take(20)
              .toList();
    final artists = query.isEmpty
        ? const <MusicGroup>[]
        : ref
              .watch(groupsProvider(CollectionKind.artist))
              .where((group) => matches(group.title))
              .take(20)
              .toList();
    final playlists = query.isEmpty
        ? const <PlaylistRow>[]
        : (ref.watch(playlistsProvider).value ?? const <PlaylistRow>[])
              .where((row) => matches(row.title))
              .take(20)
              .toList();
    final groups = [
      ...albums,
      ...artists,
      for (final row in playlists) playlistGroup(row, null),
    ];
    final duration = MidnightMotion.time(context, ref, MidnightMotion.quick);
    return CustomScrollView(
      key: const PageStorageKey('search'),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: [
        const SliverToBoxAdapter(
          child: AnimatedPageHeader(
            title: 'Search',
            subtitle: 'Find music in your library.',
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(22, 5, 22, 17),
            child: AnimatedContainer(
              duration: duration,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                boxShadow: [
                  if (_focus.hasFocus)
                    BoxShadow(
                      color: Theme.of(
                        context,
                      ).colorScheme.primary.withValues(alpha: .11),
                      blurRadius: 18,
                    ),
                ],
              ),
              child: ValueListenableBuilder(
                valueListenable: _controller,
                builder: (context, value, _) => TextField(
                  controller: _controller,
                  focusNode: _focus,
                  onChanged: _changed,
                  textInputAction: TextInputAction.search,
                  onSubmitted: (_) => _focus.unfocus(),
                  decoration: InputDecoration(
                    prefixIcon: const Icon(Icons.search_rounded),
                    hintText: 'Songs, artists, albums, playlists',
                    suffixIcon: value.text.isEmpty
                        ? null
                        : IconButton(
                            tooltip: 'Clear search',
                            onPressed: () {
                              _controller.clear();
                              _changed('');
                            },
                            icon: const Icon(Icons.close_rounded),
                          ),
                  ),
                ),
              ),
            ),
          ),
        ),
        if (query.isEmpty)
          const SliverToBoxAdapter(
            child: EmptyLibraryState(
              icon: Icons.search_rounded,
              title: 'Find something to play',
              message: 'Search your songs, artists, albums, and playlists.',
            ),
          )
        else if (results?.isLoading == true && groups.isEmpty && tracks.isEmpty)
          const SliverToBoxAdapter(child: LoadingSkeleton(rows: 4))
        else if (tracks.isEmpty && groups.isEmpty)
          const SliverToBoxAdapter(
            child: EmptyLibraryState(
              icon: Icons.search_off_rounded,
              title: 'No results',
              message: 'Try another title or artist.',
            ),
          ),
        if (groups.isNotEmpty) ...[
          const SliverToBoxAdapter(child: SectionHeading('Collections')),
          SliverList.builder(
            itemCount: groups.length,
            itemBuilder: (context, index) => GroupTile(group: groups[index]),
          ),
        ],
        if (tracks.isNotEmpty) ...[
          SliverToBoxAdapter(child: SectionHeading('Songs · ${tracks.length}')),
          SliverList.builder(
            itemCount: tracks.length,
            itemBuilder: (context, index) => TrackTile(
              track: tracks[index],
              onPlay: () => engine.playTracks(tracks, index: index),
            ),
          ),
        ],
      ],
    );
  }
}
