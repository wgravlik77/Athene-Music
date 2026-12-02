import 'dart:convert';

import 'package:drift/drift.dart';

import '../../shared/models/music.dart';
import '../../shared/models/preferences.dart';
import 'database.dart';

typedef PlaylistDetails = ({
  PlaylistRow playlist,
  List<({int id, Track? track})> entries,
});
typedef PlaybackStats = ({int count, Duration time});
typedef PlaylistSummary = ({String? coverId, int count});

class MusicRepository {
  MusicRepository(this.database);
  final MusicDatabase database;

  static Track trackOf(TrackRow row) => Track(
    id: row.id,
    sourceId: row.sourceId,
    uri: row.uri,
    title: row.title,
    artist: row.artist,
    album: row.album,
    albumId: row.albumId,
    durationMs: row.durationMs,
    trackNumber: row.trackNumber,
    year: row.year,
    genre: row.genre,
    artworkReference: row.artworkReference,
    dateAdded: row.dateAdded,
    lastModified: row.lastModified,
    folder: row.folder,
  );

  Future<void> synchronize(
    Stream<List<Track>> pages, {
    required String source,
    required bool Function() isCurrent,
  }) => database.transaction(() async {
    await (database.update(database.tracks)
          ..where((t) => t.sourceId.equals(source)))
        .write(const TracksCompanion(available: Value(false)));
    await for (final page in pages) {
      if (!isCurrent()) throw const ScanCancelled();
      await database.batch((batch) {
        batch.insertAllOnConflictUpdate(database.tracks, page.map(_row));
      });
    }
    if (!isCurrent()) throw const ScanCancelled();
  });

  Future<void> addImported(List<Track> tracks) => database.batch((batch) {
    batch.insertAllOnConflictUpdate(database.tracks, tracks.map(_row));
  });

  TracksCompanion _row(Track track) => TracksCompanion.insert(
    id: track.id,
    sourceId: track.sourceId,
    uri: track.uri,
    title: track.title,
    artist: track.artist,
    album: track.album,
    albumId: track.albumId,
    durationMs: track.durationMs,
    trackNumber: track.trackNumber,
    year: track.year,
    genre: track.genre,
    artworkReference: track.artworkReference,
    dateAdded: track.dateAdded,
    lastModified: track.lastModified,
    folder: track.folder,
    available: const Value(true),
    searchKey: Value(
      '${track.title} ${track.artistLabel} ${track.albumLabel} ${track.genre}'
          .toLowerCase(),
    ),
  );

  Expression<bool> _visible(
    Tracks t,
    Preferences preferences,
    bool mediaAccess,
  ) {
    Expression<bool> where = t.available.equals(true);
    if (!mediaAccess) where = where & t.sourceId.equals('android').not();
    if (preferences.hideShort) {
      where =
          where &
          (t.durationMs.equals(0) | t.durationMs.isBiggerOrEqualValue(30000));
    }
    for (final folder in preferences.excluded) {
      final prefix = folder.endsWith('/') ? folder : '$folder/';
      where =
          where &
          t.folder.equals(folder).not() &
          t.folder.substr(1, prefix.runes.length).equals(prefix).not();
    }
    return where;
  }

  Stream<List<Track>> watchTracks({
    required Preferences preferences,
    bool mediaAccess = true,
    TrackSort sort = TrackSort.title,
    String search = '',
    String? genre,
  }) {
    final terms = search
        .trim()
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .where((term) => term.isNotEmpty);
    final query = database.select(database.tracks)
      ..where((t) {
        var condition = _visible(t, preferences, mediaAccess);
        if (genre != null) condition = condition & t.genre.equals(genre);
        for (final term in terms) {
          condition = condition & t.searchKey.contains(term);
        }
        return condition;
      })
      ..orderBy([
        (t) => switch (sort) {
          TrackSort.title => OrderingTerm.asc(t.title.collate(Collate.noCase)),
          TrackSort.artist => OrderingTerm.asc(
            t.artist.collate(Collate.noCase),
          ),
          TrackSort.album => OrderingTerm.asc(t.album.collate(Collate.noCase)),
          TrackSort.newest => OrderingTerm.desc(t.dateAdded),
          TrackSort.duration => OrderingTerm.desc(t.durationMs),
        },
        (t) => OrderingTerm.asc(t.title.collate(Collate.noCase)),
        (t) => OrderingTerm.asc(t.id),
      ]);
    return query.watch().map(
      (rows) => rows.map(trackOf).toList(growable: false),
    );
  }

  Stream<List<String>> watchFolders() {
    final t = database.tracks;
    final query = database.selectOnly(t, distinct: true)
      ..addColumns([t.folder])
      ..where(t.available.equals(true) & t.folder.isNotValue(''))
      ..orderBy([OrderingTerm.asc(t.folder)]);
    return query.watch().map(
      (rows) => rows.map((r) => r.read(t.folder)!).toList(),
    );
  }

  Future<Map<String, Track>> resolveTracks(
    Iterable<String> ids, {
    bool mediaAccess = true,
  }) async {
    final result = <String, Track>{};
    final keys = ids.toSet().toList();
    for (var i = 0; i < keys.length; i += 500) {
      final chunk = keys.skip(i).take(500);
      final rows =
          await (database.select(database.tracks)..where(
                (t) =>
                    t.id.isIn(chunk) &
                    t.available.equals(true) &
                    (mediaAccess
                        ? const Constant(true)
                        : t.sourceId.equals('android').not()),
              ))
              .get();
      result.addEntries(rows.map((row) => MapEntry(row.id, trackOf(row))));
    }
    return result;
  }

  Stream<Set<String>> watchFavorites() => database
      .select(database.favorites)
      .watch()
      .map((rows) => rows.map((r) => r.trackId).toSet());

  Future<void> toggleFavorite(String id) => database.transaction(() async {
    final deleted = await (database.delete(
      database.favorites,
    )..where((t) => t.trackId.equals(id))).go();
    if (deleted == 0) {
      await database
          .into(database.favorites)
          .insert(
            FavoritesCompanion.insert(trackId: id, addedAt: DateTime.now()),
          );
    }
  });

  Stream<List<PlaylistRow>> watchPlaylists() =>
      (database.select(database.playlists)..orderBy([
            (p) => OrderingTerm.desc(p.updatedAt),
            (p) => OrderingTerm.desc(p.id),
          ]))
          .watch();

  Stream<Map<int, PlaylistSummary>> watchPlaylistSummaries() => database
      .customSelect(
        'SELECT list.playlist_id, COUNT(*) AS count, '
        '(SELECT entry.track_id FROM playlist_entries entry '
        'JOIN tracks ON tracks.id = entry.track_id '
        'WHERE entry.playlist_id = list.playlist_id AND tracks.available = 1 '
        'ORDER BY entry.position LIMIT 1) AS cover '
        'FROM playlist_entries list GROUP BY list.playlist_id',
        readsFrom: {database.playlistEntries, database.tracks},
      )
      .watch()
      .map(
        (rows) => {
          for (final row in rows)
            row.read<int>('playlist_id'): (
              coverId: row.readNullable<String>('cover'),
              count: row.read<int>('count'),
            ),
        },
      );

  Stream<PlaylistDetails?> watchPlaylist(int id, Set<String> visible) {
    final p = database.playlists;
    final e = database.playlistEntries;
    final t = database.tracks;
    final query =
        database.select(p).join([
            leftOuterJoin(e, e.playlistId.equalsExp(p.id)),
            leftOuterJoin(
              t,
              t.id.equalsExp(e.trackId) & t.available.equals(true),
            ),
          ])
          ..where(p.id.equals(id))
          ..orderBy([OrderingTerm.asc(e.position)]);
    return query.watch().map(
      (rows) => rows.isEmpty
          ? null
          : (
              playlist: rows.first.readTable(p),
              entries: [
                for (final row in rows)
                  if (row.readTableOrNull(e) case final entry?)
                    (
                      id: entry.id,
                      track: switch (row.readTableOrNull(t)) {
                        final track? when visible.contains(track.id) => trackOf(
                          track,
                        ),
                        _ => null,
                      },
                    ),
              ],
            ),
    );
  }

  Future<int> createPlaylist(
    String title, {
    String description = '',
    List<String> trackIds = const [],
  }) => database.transaction(() async {
    final now = DateTime.now();
    final id = await database
        .into(database.playlists)
        .insert(
          PlaylistsCompanion.insert(
            title: _playlistTitle(title),
            description: Value(description.trim()),
            createdAt: now,
            updatedAt: now,
          ),
        );
    await addTracks(id, trackIds);
    return id;
  });

  String _playlistTitle(String title) {
    if (title.trim().isEmpty) throw ArgumentError('A playlist needs a name.');
    return title.trim();
  }

  Future<void> updatePlaylist(
    int id, {
    String? title,
    String? description,
    Value<String?> artwork = const Value.absent(),
  }) => (database.update(database.playlists)..where((p) => p.id.equals(id)))
      .write(
        PlaylistsCompanion(
          title: title == null
              ? const Value.absent()
              : Value(_playlistTitle(title)),
          description: description == null
              ? const Value.absent()
              : Value(description.trim()),
          customArtwork: artwork,
          updatedAt: Value(DateTime.now()),
        ),
      );

  Future<void> deletePlaylist(int id) =>
      (database.delete(database.playlists)..where((p) => p.id.equals(id))).go();

  Future<List<PlaylistEntryRow>> _entries(int id) =>
      (database.select(database.playlistEntries)
            ..where((e) => e.playlistId.equals(id))
            ..orderBy([(e) => OrderingTerm.asc(e.position)]))
          .get();

  Future<void> addTracks(int id, List<String> trackIds) =>
      database.transaction(() async {
        if (trackIds.isEmpty) return;
        final entries = await _entries(id);
        final start = (entries.lastOrNull?.position ?? -1) + 1;
        final now = DateTime.now();
        await database.batch(
          (batch) => batch.insertAll(database.playlistEntries, [
            for (final (index, trackId) in trackIds.indexed)
              PlaylistEntriesCompanion.insert(
                playlistId: id,
                trackId: trackId,
                position: start + index,
                addedAt: now,
              ),
          ]),
        );
        await updatePlaylist(id);
      });

  Future<void> removeEntry(int playlist, int entry) => database.transaction(
    () async {
      await (database.delete(
        database.playlistEntries,
      )..where((e) => e.playlistId.equals(playlist) & e.id.equals(entry))).go();
      await updatePlaylist(playlist);
    },
  );

  Future<void> reorder(int playlist, int entry, int? beforeEntry) =>
      database.transaction(() async {
        final ids = (await _entries(playlist)).map((e) => e.id).toList();
        if (beforeEntry == entry ||
            !ids.contains(entry) ||
            (beforeEntry != null && !ids.contains(beforeEntry))) {
          return;
        }
        ids.remove(entry);
        ids.insert(
          beforeEntry == null ? ids.length : ids.indexOf(beforeEntry),
          entry,
        );
        await database.batch((batch) {
          for (final (position, id) in ids.indexed) {
            batch.update(
              database.playlistEntries,
              PlaylistEntriesCompanion(position: Value(position)),
              where: (e) => e.id.equals(id),
            );
          }
        });
        await updatePlaylist(playlist);
      });

  Future<void> saveSession(Session session) => database
      .into(database.playbackSessions)
      .insertOnConflictUpdate(
        PlaybackSessionsCompanion.insert(
          id: const Value(0),
          currentTrackId: Value(session.currentTrackId),
          queue: jsonEncode({'ids': session.queue, 'index': session.index}),
          currentPositionMs: session.position.inMilliseconds,
          repeatMode: session.repeat.name,
          shuffleEnabled: session.shuffle,
          shuffleOrder: jsonEncode(session.order),
        ),
      );

  Future<Session?> readSession() async {
    final row = await (database.select(
      database.playbackSessions,
    )..where((s) => s.id.equals(0))).getSingleOrNull();
    if (row == null) return null;
    final data = jsonDecode(row.queue) as Map<String, dynamic>;
    return Session.fromJson({
      'queue': data['ids'],
      'index': data['index'],
      'position': row.currentPositionMs,
      'repeat': row.repeatMode,
      'shuffle': row.shuffleEnabled,
      'order': jsonDecode(row.shuffleOrder),
    });
  }

  Future<String?> readSetting(String key) async {
    final row = await (database.select(
      database.settings,
    )..where((s) => s.key.equals(key))).getSingleOrNull();
    return row?.payload;
  }

  Future<void> writeSetting(String key, String content) => database
      .into(database.settings)
      .insertOnConflictUpdate(
        SettingsCompanion.insert(key: key, payload: content),
      );

  Future<Preferences> readPreferences() async {
    final value = await readSetting('preferences');
    return value == null
        ? const Preferences()
        : Preferences.fromJson(jsonDecode(value) as Map<String, dynamic>);
  }

  Future<void> savePreferences(Preferences preferences) =>
      database.transaction(() async {
        await writeSetting('preferences', jsonEncode(preferences.toJson()));
        if (!preferences.resume) {
          await database.delete(database.playbackSessions).go();
        }
      });

  Future<int> recordPlay(String id, int durationMs) => database
      .into(database.playbackHistory)
      .insert(
        PlaybackHistoryCompanion.insert(
          trackId: id,
          playedAt: DateTime.now(),
          listenedMs: durationMs,
        ),
      );

  Future<void> recordListening(int id, int durationMs) =>
      (database.update(database.playbackHistory)..where((h) => h.id.equals(id)))
          .write(PlaybackHistoryCompanion(listenedMs: Value(durationMs)));

  Stream<List<String>> watchRecent() => database
      .customSelect(
        'SELECT track_id FROM playback_history GROUP BY track_id ORDER BY max(id) DESC LIMIT 100',
        readsFrom: {database.playbackHistory},
      )
      .watch()
      .map((rows) => rows.map((row) => row.read<String>('track_id')).toList());

  Stream<PlaybackStats> watchStats() => database
      .customSelect(
        'SELECT count(*) AS plays, coalesce(sum(listened_ms), 0) AS elapsed FROM playback_history',
        readsFrom: {database.playbackHistory},
      )
      .watchSingle()
      .map(
        (row) => (
          count: row.read<int>('plays'),
          time: Duration(milliseconds: row.read<int>('elapsed')),
        ),
      );

  Future<String> exportPlaylist(int id) async {
    final playlist = await (database.select(
      database.playlists,
    )..where((p) => p.id.equals(id))).getSingle();
    final entries = database.playlistEntries;
    final tracks = database.tracks;
    final query =
        database.select(entries).join([
            innerJoin(tracks, entries.trackId.equalsExp(tracks.id)),
          ])
          ..where(entries.playlistId.equals(id))
          ..orderBy([OrderingTerm.asc(entries.position)]);
    return const JsonEncoder.withIndent('  ').convert({
      'format': 'midnight-audio/1',
      'title': playlist.title,
      'description': playlist.description,
      'tracks': [
        for (final row in await query.get())
          {
            'id': row.readTable(tracks).id,
            'title': row.readTable(tracks).title,
            'artist': row.readTable(tracks).artist,
            'album': row.readTable(tracks).album,
            'durationMs': row.readTable(tracks).durationMs,
          },
      ],
    });
  }

  Future<({int id, int missing})> importPlaylist(
    String text,
    List<Track> tracks,
  ) async {
    final decoded = jsonDecode(text);
    if (decoded is! Map ||
        decoded['format'] != 'midnight-audio/1' ||
        decoded['title'] is! String ||
        decoded['tracks'] is! List) {
      throw const FormatException('Choose an Athene playlist JSON file.');
    }
    String fingerprint(
      Object? title,
      Object? artist,
      Object? album,
      Object? duration,
    ) => jsonEncode([title, artist, album, duration]).toLowerCase();
    final byId = {for (final track in tracks) track.id: track};
    final byTags = {
      for (final track in tracks)
        fingerprint(track.title, track.artist, track.album, track.durationMs):
            track,
    };
    final matched = <String>[];
    var missing = 0;
    for (final item in decoded['tracks'] as List) {
      if (item is! Map) {
        throw const FormatException('The playlist contains invalid tracks.');
      }
      final key = fingerprint(
        item['title'],
        item['artist'],
        item['album'],
        item['durationMs'],
      );
      final candidate = byId[item['id']];
      final match =
          candidate != null &&
              fingerprint(
                    candidate.title,
                    candidate.artist,
                    candidate.album,
                    candidate.durationMs,
                  ) ==
                  key
          ? candidate
          : byTags[key];
      if (match == null) {
        missing++;
      } else {
        matched.add(match.id);
      }
    }
    final id = await createPlaylist(
      decoded['title'] as String,
      description: decoded['description'] as String? ?? '',
      trackIds: matched,
    );
    return (id: id, missing: missing);
  }
}

class ScanCancelled implements Exception {
  const ScanCancelled();
}
