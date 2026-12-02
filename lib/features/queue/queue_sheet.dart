import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/motion/motion.dart';
import '../../app/providers.dart';
import '../../core/audio/playback_engine.dart';
import '../../shared/models/music.dart';
import '../../shared/widgets/artwork.dart';
import '../../shared/widgets/common.dart';
import '../../shared/widgets/track_tile.dart';

Future<void> showQueue(BuildContext context, WidgetRef ref) =>
    showMotionSheet<void>(context, ref, (_) => const _QueueSheet());

class _QueueSheet extends ConsumerWidget {
  const _QueueSheet();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final engine = ref.watch(playerProvider);
    final current = ref.watch(playerFrameProvider).value;
    return SizedBox(
      height: math.min(620, MediaQuery.sizeOf(context).height * .73),
      child: ValueListenableBuilder<List<QueueTrack>>(
        valueListenable: engine.upcoming,
        builder: (context, entries, _) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 2, 16, 2),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Queue',
                      style: Theme.of(context).textTheme.headlineMedium,
                    ),
                  ),
                  if (entries.isNotEmpty)
                    PopupMenuButton<String>(
                      tooltip: 'Queue options',
                      onSelected: (value) {
                        if (value == 'keep') {
                          engine.clearUpcoming();
                        } else {
                          engine.clearQueue();
                        }
                      },
                      itemBuilder: (_) => [
                        if (entries.length > 1)
                          const PopupMenuItem(
                            value: 'keep',
                            child: Text('Keep current track'),
                          ),
                        const PopupMenuItem(
                          value: 'clear',
                          child: Text('Clear queue'),
                        ),
                      ],
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 6, 22, 13),
              child: Text(
                '${trackCount(entries.length)}${current?.shuffle == true ? '  ·  Shuffle' : ''}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
            const Divider(),
            Expanded(
              child: entries.isEmpty
                  ? const EmptyLibraryState(
                      icon: Icons.queue_music_rounded,
                      title: 'The queue is empty',
                      message: 'Play a song or add tracks from your library.',
                    )
                  : ReorderableListView.builder(
                      buildDefaultDragHandles: false,
                      padding: const EdgeInsets.only(bottom: 12),
                      itemCount: entries.length,
                      onReorderItem: (old, target) {
                        final beforeIndex = target >= old ? target + 1 : target;
                        final before = beforeIndex >= entries.length
                            ? null
                            : entries[beforeIndex].token;
                        engine.reorderQueue(entries[old].token, before);
                      },
                      itemBuilder: (context, index) {
                        final entry = entries[index];
                        final active = entry.token == current?.current?.token;
                        return ListTile(
                          key: ValueKey(entry.token),
                          selected: active,
                          selectedColor: Theme.of(context).colorScheme.primary,
                          selectedTileColor: Theme.of(
                            context,
                          ).colorScheme.primary.withValues(alpha: .08),
                          contentPadding: const EdgeInsets.only(
                            left: 22,
                            right: 10,
                          ),
                          leading: AlbumArtwork(
                            track: entry.track,
                            size: 42,
                            animate: false,
                          ),
                          title: Text(
                            entry.track.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(
                            entry.track.artistLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (active)
                                EqualizerIndicator(
                                  playing: current?.playing ?? false,
                                ),
                              IconButton(
                                tooltip: 'Remove from queue',
                                onPressed: () =>
                                    engine.removeQueueTrack(entry.token),
                                icon: const Icon(Icons.close_rounded, size: 19),
                              ),
                              ReorderableDragStartListener(
                                index: index,
                                child: const Tooltip(
                                  message: 'Drag to reorder',
                                  child: Padding(
                                    padding: EdgeInsets.all(10),
                                    child: Icon(
                                      Icons.drag_handle_rounded,
                                      size: 20,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          onTap: () => engine.playQueueTrack(entry.token),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
