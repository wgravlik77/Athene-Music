import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:synchronized/synchronized.dart';

import '../core/database/database.dart';
import '../core/database/music_repository.dart';
import '../shared/models/music.dart';
import '../shared/models/preferences.dart';
import 'runtime.dart';

final runtimeProvider = Provider<MidnightRuntime>(
  (ref) => throw StateError('Athene has not initialized.'),
);
final repositoryProvider = Provider(
  (ref) => ref.watch(runtimeProvider).repository,
);
final mediaProvider = Provider((ref) => ref.watch(runtimeProvider).media);
final playerProvider = Provider((ref) => ref.watch(runtimeProvider).player);
final playerFrameProvider = StreamProvider(
  (ref) => ref.watch(playerProvider).frames,
);

final preferencesProvider =
    NotifierProvider<PreferencesController, Preferences>(
      PreferencesController.new,
    );

class PreferencesController extends Notifier<Preferences> {
  final _writes = Lock();
  @override
  Preferences build() => ref.watch(runtimeProvider).preferences;

  Future<void> update(Preferences Function(Preferences) apply) =>
      _writes.synchronized(() async {
        final next = apply(state);
        await ref.read(repositoryProvider).savePreferences(next);
        state = next;
        await ref.read(playerProvider).applyPreferences(next);
      });
}

typedef LibraryStatus = ({bool access, bool scanning, String? error});

final libraryStatusProvider =
    NotifierProvider<LibraryController, LibraryStatus>(LibraryController.new);

class LibraryController extends Notifier<LibraryStatus> {
  StreamSubscription<void>? _events;
  Timer? _debounce;
  DateTime? _lastScan;
  bool _active = true, _again = false;
  int _generation = 0;

  @override
  LibraryStatus build() {
    final runtime = ref.watch(runtimeProvider);
    if (runtime.media.scansDevice) {
      _events = runtime.media.changes.listen((_) {
        _debounce?.cancel();
        _debounce = Timer(
          const Duration(milliseconds: 750),
          () => unawaited(scan()),
        );
      }, onError: (Object error) => debugPrint('Media observer: $error'));
    }
    ref.onDispose(() {
      _active = false;
      _generation++;
      _debounce?.cancel();
      unawaited(_events?.cancel());
    });
    if (runtime.media.scansDevice && runtime.mediaAccess) {
      Future<void>.microtask(scan);
    }
    return (access: runtime.mediaAccess, scanning: false, error: null);
  }

  Future<bool> requestAccess() async {
    try {
      final granted = await ref.read(mediaProvider).requestPermission();
      if (!_active) return false;
      state = (access: granted, scanning: state.scanning, error: null);
      if (granted) {
        await scan();
        await ref.read(playerProvider).restore(mediaAccess: true);
      }
      return granted;
    } catch (error) {
      if (_active) {
        state = (
          access: state.access,
          scanning: false,
          error: displayError(error),
        );
      }
      return false;
    }
  }

  Future<void> foreground() async {
    if (!ref.read(mediaProvider).scansDevice) return;
    try {
      final access = await ref.read(mediaProvider).permission();
      if (!_active) return;
      if (access == state.access) {
        final lastScan = _lastScan;
        if (access &&
            !state.scanning &&
            (lastScan == null ||
                DateTime.now().difference(lastScan) >
                    const Duration(seconds: 30))) {
          await scan();
        }
        return;
      }
      _generation++;
      state = (access: access, scanning: state.scanning, error: null);
      if (access) {
        await scan();
        await ref.read(playerProvider).restore(mediaAccess: true);
      }
    } catch (error) {
      if (_active) {
        state = (
          access: state.access,
          scanning: state.scanning,
          error: displayError(error),
        );
      }
    }
  }

  Future<void> scan() async {
    if (!_active || !state.access || !ref.read(mediaProvider).scansDevice) {
      return;
    }
    if (state.scanning) {
      _again = true;
      return;
    }
    final generation = _generation;
    state = (access: true, scanning: true, error: null);
    String? errorMessage;
    try {
      await ref
          .read(repositoryProvider)
          .synchronize(
            ref.read(mediaProvider).scan(),
            source: 'android',
            isCurrent: () => _active && generation == _generation,
          );
      _lastScan = DateTime.now();
    } on ScanCancelled {
      // The permission changed before the scan completed.
    } catch (error, stack) {
      debugPrint('Media scan: $error\n$stack');
      errorMessage = displayError(error);
    } finally {
      if (_active) {
        state = (access: state.access, scanning: false, error: errorMessage);
        if (_again) {
          _again = false;
          unawaited(scan());
        }
      }
    }
  }

  Future<int> importAudio() async {
    final repository = ref.read(repositoryProvider);
    final tracks = await ref.read(mediaProvider).importAudio();
    final existing = await repository.resolveTracks(
      tracks.map((track) => track.id),
    );
    final added = <Track>[];
    final ids = existing.keys.toSet();
    for (final track in tracks) {
      if (ids.add(track.id)) {
        added.add(track);
      } else {
        await File.fromUri(Uri.parse(track.uri)).delete();
      }
    }
    await repository.addImported(added);
    return added.length;
  }
}

typedef TrackQuery = ({String text, TrackSort sort, String? genre});

final tracksQueryProvider = StreamProvider.autoDispose
    .family<List<Track>, TrackQuery>((ref, query) {
      final repository = ref.watch(repositoryProvider);
      final prefs = ref.watch(
        preferencesProvider.select((p) => (p.hideShort, p.excluded)),
      );
      final access = ref.watch(
        libraryStatusProvider.select((status) => status.access),
      );
      return repository.watchTracks(
        preferences: Preferences(hideShort: prefs.$1, excluded: prefs.$2),
        mediaAccess: access,
        sort: query.sort,
        search: query.text,
        genre: query.genre,
      );
    });

final tracksProvider = Provider(
  (ref) => ref.watch(
    tracksQueryProvider((text: '', sort: TrackSort.title, genre: null)),
  ),
);
final favoriteIdsProvider = StreamProvider(
  (ref) => ref.watch(repositoryProvider).watchFavorites(),
);
final playlistsProvider = StreamProvider(
  (ref) => ref.watch(repositoryProvider).watchPlaylists(),
);
final playlistSummariesProvider = StreamProvider(
  (ref) => ref.watch(repositoryProvider).watchPlaylistSummaries(),
);
final recentIdsProvider = StreamProvider(
  (ref) => ref.watch(repositoryProvider).watchRecent(),
);
final foldersProvider = StreamProvider.autoDispose(
  (ref) => ref.watch(repositoryProvider).watchFolders(),
);
final statsProvider = StreamProvider.autoDispose(
  (ref) => ref.watch(repositoryProvider).watchStats(),
);

final groupsProvider = Provider.autoDispose
    .family<List<MusicGroup>, CollectionKind>((ref, kind) {
      final tracks = ref.watch(tracksProvider).value ?? const <Track>[];
      if (kind == CollectionKind.favorites) {
        final ids = ref.watch(favoriteIdsProvider).value ?? const <String>{};
        return [
          MusicGroup(
            kind,
            'all',
            'Favorite tracks',
            '',
            tracks.where((t) => ids.contains(t.id)).toList(),
          ),
        ];
      }
      final byId = {for (final track in tracks) track.id: track};
      if (kind == CollectionKind.recent) {
        final ids = ref.watch(recentIdsProvider).value ?? const <String>[];
        return [
          MusicGroup(kind, 'all', 'Recently played', '', [
            for (final id in ids) ?byId[id],
          ]),
        ];
      }
      return groupTracks(tracks, kind);
    });

final playlistDetailProvider = StreamProvider.autoDispose
    .family<PlaylistDetails?, int>((ref, id) {
      final visible = ref.watch(tracksProvider).value ?? const <Track>[];
      return ref
          .watch(repositoryProvider)
          .watchPlaylist(id, visible.map((t) => t.id).toSet());
    });

MusicGroup playlistGroup(PlaylistRow row, Track? cover, {int? count}) =>
    MusicGroup(
      CollectionKind.playlist,
      row.id.toString(),
      row.title,
      row.description.isEmpty && count != null
          ? trackCount(count)
          : row.description,
      cover == null ? const [] : [cover],
      customArtwork: row.customArtwork,
    );
