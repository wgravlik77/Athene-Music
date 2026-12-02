import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:path_provider/path_provider.dart';

import '../../app/motion/motion.dart';
import '../../app/providers.dart';
import '../../app/runtime.dart';
import '../../core/database/database.dart';
import '../../core/platform/picked_text.dart';
import '../../shared/models/music.dart';
import '../../shared/widgets/common.dart';

Future<void> editPlaylist(
  BuildContext context,
  WidgetRef ref, {
  PlaylistRow? playlist,
  Track? firstTrack,
}) async {
  final repository = ref.read(repositoryProvider);
  final value = await showDialog<({String title, String description})>(
    context: context,
    builder: (context) => _PlaylistDialog(playlist: playlist),
  );
  if (value == null || !context.mounted) return;
  try {
    if (playlist != null) {
      await repository.updatePlaylist(
        playlist.id,
        title: value.title,
        description: value.description,
      );
    } else {
      final id = await repository.createPlaylist(
        value.title,
        description: value.description,
        trackIds: firstTrack == null ? [] : [firstTrack.id],
      );
      if (context.mounted) context.push('/collection/playlist/$id');
    }
  } catch (error) {
    if (context.mounted) showNotice(context, displayError(error));
  }
}

class _PlaylistDialog extends StatefulWidget {
  const _PlaylistDialog({this.playlist});
  final PlaylistRow? playlist;
  @override
  State<_PlaylistDialog> createState() => _PlaylistDialogState();
}

class _PlaylistDialogState extends State<_PlaylistDialog> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.playlist?.title);
  late final _description = TextEditingController(
    text: widget.playlist?.description,
  );

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.playlist == null ? 'New playlist' : 'Edit playlist'),
    scrollable: true,
    content: Form(
      key: _form,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextFormField(
            controller: _name,
            autofocus: true,
            maxLength: 80,
            decoration: const InputDecoration(labelText: 'Name'),
            validator: (value) =>
                value == null || value.trim().isEmpty ? 'Enter a name' : null,
          ),
          const SizedBox(height: 8),
          TextFormField(
            controller: _description,
            maxLength: 240,
            maxLines: 2,
            decoration: const InputDecoration(
              labelText: 'Description (optional)',
            ),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () {
          if (_form.currentState!.validate()) {
            Navigator.pop(context, (
              title: _name.text,
              description: _description.text,
            ));
          }
        },
        child: const Text('Save'),
      ),
    ],
  );
}

Future<void> addToPlaylist(
  BuildContext context,
  WidgetRef ref,
  Track track,
) async {
  final repository = ref.read(repositoryProvider);
  final selected = await showMotionSheet<int>(
    context,
    ref,
    (context) => Consumer(
      builder: (context, ref, _) {
        final playlists =
            ref.watch(playlistsProvider).value ?? const <PlaylistRow>[];
        return SizedBox(
          height: 330,
          child: Column(
            children: [
              const SectionHeading('Add to playlist'),
              ListTile(
                leading: const Icon(Icons.add_rounded),
                title: const Text('New playlist'),
                onTap: () => Navigator.pop(context, -1),
              ),
              Expanded(
                child: ListView.builder(
                  itemCount: playlists.length,
                  itemBuilder: (context, index) {
                    final playlist = playlists[index];
                    return ListTile(
                      leading: const Icon(Icons.queue_music_rounded),
                      title: Text(playlist.title),
                      onTap: () => Navigator.pop(context, playlist.id),
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    ),
  );
  if (!context.mounted || selected == null) return;
  if (selected < 0) {
    await editPlaylist(context, ref, firstTrack: track);
    return;
  }
  try {
    await repository.addTracks(selected, [track.id]);
    if (context.mounted) showNotice(context, 'Added to playlist');
  } catch (error) {
    if (context.mounted) showNotice(context, displayError(error));
  }
}

Future<void> pickPlaylistTracks(
  BuildContext context,
  WidgetRef ref,
  int id,
) async {
  final repository = ref.read(repositoryProvider);
  final selected = await showMotionSheet<List<String>>(
    context,
    ref,
    (_) => const _TrackPicker(),
  );
  if (selected == null || selected.isEmpty) return;
  try {
    await repository.addTracks(id, selected);
    if (context.mounted) {
      showNotice(context, 'Added ${trackCount(selected.length)}');
    }
  } catch (error) {
    if (context.mounted) showNotice(context, displayError(error));
  }
}

class _TrackPicker extends ConsumerStatefulWidget {
  const _TrackPicker();
  @override
  ConsumerState<_TrackPicker> createState() => _TrackPickerState();
}

class _TrackPickerState extends ConsumerState<_TrackPicker> {
  final _selected = <String>{};
  String _query = '';
  @override
  Widget build(BuildContext context) {
    final tracks = ref.watch(tracksProvider).value ?? const <Track>[];
    final filtered = tracks
        .where(
          (track) => '${track.title} ${track.artist} ${track.album}'
              .toLowerCase()
              .contains(_query),
        )
        .toList();
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * .56,
      child: Column(
        children: [
          const SectionHeading('Add tracks'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            child: TextField(
              decoration: const InputDecoration(
                hintText: 'Find a track',
                prefixIcon: Icon(Icons.search_rounded),
              ),
              onChanged: (value) =>
                  setState(() => _query = value.trim().toLowerCase()),
            ),
          ),
          Expanded(
            child: filtered.isEmpty
                ? const Center(child: Text('No matching tracks'))
                : ListView.builder(
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    itemCount: filtered.length,
                    itemBuilder: (context, index) {
                      final track = filtered[index];
                      return CheckboxListTile(
                        value: _selected.contains(track.id),
                        title: Text(
                          track.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          track.artistLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        onChanged: (value) => setState(() {
                          if (value ?? false) {
                            _selected.add(track.id);
                          } else {
                            _selected.remove(track.id);
                          }
                        }),
                      );
                    },
                  ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 8, 18, 12),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: _selected.isEmpty
                    ? null
                    : () => Navigator.pop(context, _selected.toList()),
                child: Text(
                  _selected.isEmpty
                      ? 'Select tracks'
                      : 'Add ${_selected.length}',
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

Future<void> removePlaylist(
  BuildContext context,
  WidgetRef ref,
  PlaylistRow playlist,
) async {
  final repository = ref.read(repositoryProvider);
  final approved = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Delete playlist?'),
      content: Text('“${playlist.title}” will be removed from your playlists.'),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Delete'),
        ),
      ],
    ),
  );
  if (approved != true) return;
  try {
    await repository.deletePlaylist(playlist.id);
    if (context.mounted && context.canPop()) context.pop();
    await _discardCover(playlist.customArtwork);
  } catch (error) {
    if (context.mounted) showNotice(context, displayError(error));
  }
}

Future<void> changePlaylistCover(
  BuildContext context,
  WidgetRef ref,
  PlaylistRow playlist, {
  bool reset = false,
}) async {
  final repository = ref.read(repositoryProvider);
  File? copied;
  try {
    if (!reset) {
      final result = await FilePicker.pickFile(type: FileType.image);
      if (result == null) return;
      final directory = Directory(
        '${(await getApplicationSupportDirectory()).path}/playlist-covers',
      );
      await directory.create(recursive: true);
      final extension = (result.extension ?? 'img').replaceAll(
        RegExp('[^a-zA-Z0-9]'),
        '',
      );
      copied = File(
        '${directory.path}/${playlist.id}-${DateTime.now().microsecondsSinceEpoch}.$extension',
      );
      final writer = copied.openWrite();
      var bytes = 0;
      try {
        await for (final chunk in result.readAsByteStream()) {
          bytes += chunk.length;
          if (bytes > 25 * 1024 * 1024) {
            throw const FormatException('Choose a cover under 25 MB.');
          }
          writer.add(chunk);
        }
      } finally {
        await writer.close();
      }
    }
    await repository.updatePlaylist(playlist.id, artwork: Value(copied?.path));
  } catch (error) {
    await _discardCover(copied?.path);
    if (context.mounted) showNotice(context, displayError(error));
    return;
  }
  await _discardCover(playlist.customArtwork);
}

Future<void> _discardCover(String? path) async {
  if (path == null) return;
  try {
    await File(path).delete();
  } on FileSystemException {
    // The old cover may already have been removed.
  }
}

Future<void> exportPlaylist(
  BuildContext context,
  WidgetRef ref,
  PlaylistRow playlist,
) async {
  final repository = ref.read(repositoryProvider);
  try {
    final contents = await repository.exportPlaylist(playlist.id);
    final name = playlist.title
        .replaceAll(RegExp(r'[^a-zA-Z0-9_\- ]'), '')
        .trim();
    final path = await FilePicker.saveFile(
      dialogTitle: 'Export playlist',
      fileName: '${name.isEmpty ? 'playlist' : name}.json',
      mimeType: 'application/json',
      bytes: utf8.encode(contents),
    );
    if (path != null && context.mounted) {
      showNotice(context, 'Playlist exported');
    }
  } catch (error) {
    if (context.mounted) showNotice(context, displayError(error));
  }
}

Future<void> importPlaylist(BuildContext context, WidgetRef ref) async {
  final repository = ref.read(repositoryProvider);
  final tracks = ref.read(tracksProvider).value ?? const <Track>[];
  try {
    final picked = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['json'],
    );
    if (picked == null) return;
    final imported = await repository.importPlaylist(
      await readPickedText(picked, maxMegabytes: 10),
      tracks,
    );
    if (context.mounted) {
      context.push('/collection/playlist/${imported.id}');
      showNotice(
        context,
        imported.missing == 0
            ? 'Playlist imported'
            : 'Playlist imported · ${imported.missing} unavailable',
      );
    }
  } catch (error) {
    if (context.mounted) showNotice(context, displayError(error));
  }
}
