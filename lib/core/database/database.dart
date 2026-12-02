import 'package:drift/drift.dart';

part 'database.g.dart';

@DataClassName('TrackRow')
class Tracks extends Table {
  TextColumn get id => text()();
  TextColumn get sourceId => text()();
  TextColumn get uri => text()();
  TextColumn get title => text()();
  TextColumn get artist => text()();
  TextColumn get album => text()();
  TextColumn get albumId => text()();
  IntColumn get durationMs => integer()();
  IntColumn get trackNumber => integer()();
  IntColumn get year => integer()();
  TextColumn get genre => text()();
  TextColumn get artworkReference => text()();
  IntColumn get dateAdded => integer()();
  IntColumn get lastModified => integer()();
  TextColumn get folder => text()();
  TextColumn get searchKey => text().withDefault(const Constant(''))();
  BoolColumn get available => boolean().withDefault(const Constant(true))();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('PlaylistRow')
class Playlists extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get title => text()();
  TextColumn get description => text().withDefault(const Constant(''))();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  TextColumn get customArtwork => text().nullable()();
}

@DataClassName('PlaylistEntryRow')
class PlaylistEntries extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get playlistId =>
      integer().references(Playlists, #id, onDelete: KeyAction.cascade)();
  TextColumn get trackId => text().references(Tracks, #id)();
  IntColumn get position => integer()();
  DateTimeColumn get addedAt => dateTime()();
}

@DataClassName('FavoriteRow')
class Favorites extends Table {
  TextColumn get trackId => text().references(Tracks, #id)();
  DateTimeColumn get addedAt => dateTime()();
  @override
  Set<Column> get primaryKey => {trackId};
}

@DataClassName('HistoryRow')
class PlaybackHistory extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get trackId => text().references(Tracks, #id)();
  DateTimeColumn get playedAt => dateTime()();
  IntColumn get listenedMs => integer()();
}

@DataClassName('SettingRow')
class Settings extends Table {
  TextColumn get key => text()();
  TextColumn get payload => text()();
  @override
  Set<Column> get primaryKey => {key};
}

@DataClassName('PlaybackSessionRow')
class PlaybackSessions extends Table {
  IntColumn get id => integer()();
  TextColumn get currentTrackId => text().nullable()();
  TextColumn get queue => text()();
  IntColumn get currentPositionMs => integer()();
  TextColumn get repeatMode => text()();
  BoolColumn get shuffleEnabled => boolean()();
  TextColumn get shuffleOrder => text()();
  @override
  Set<Column> get primaryKey => {id};
}

@DriftDatabase(
  tables: [
    Tracks,
    Playlists,
    PlaylistEntries,
    Favorites,
    PlaybackHistory,
    Settings,
    PlaybackSessions,
  ],
)
class MusicDatabase extends _$MusicDatabase {
  MusicDatabase(super.executor);

  @override
  int get schemaVersion => 2;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async {
      await m.createAll();
      await _indexes();
    },
    onUpgrade: (m, from, to) async {
      if (from < 2) {
        await m.addColumn(tracks, tracks.searchKey);
        await customStatement(
          "UPDATE tracks SET search_key = lower(title || ' ' || artist || ' ' || album || ' ' || genre)",
        );
        await _indexes();
      }
    },
    beforeOpen: (_) => customStatement('PRAGMA foreign_keys = ON'),
  );

  Future<void> _indexes() async {
    await customStatement(
      'CREATE INDEX IF NOT EXISTS track_source ON tracks(source_id, available)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS playlist_order ON playlist_entries(playlist_id, position)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS history_recent ON playback_history(played_at DESC, id DESC)',
    );
  }
}
