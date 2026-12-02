import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:athene/core/database/database.dart';
import 'package:athene/core/database/music_repository.dart';
import 'package:athene/shared/models/music.dart';
import 'package:athene/shared/models/preferences.dart';

import 'support/fixtures.dart';

void main() {
  late MusicDatabase database;
  late MusicRepository repository;
  final a = sample(
    'a',
    title: 'Альфа',
    artist: 'Night',
    folder: 'Music/Ambient',
    added: 20,
  );
  final b = sample(
    'b',
    title: 'Signal',
    folder: 'Music/Recordings',
    durationMs: 15000,
    added: 50,
  );
  final c = sample(
    'c',
    title: '100% Target',
    artist: 'Other',
    genre: 'Jazz',
    durationMs: 330000,
  );

  setUp(() async {
    database = MusicDatabase(NativeDatabase.memory());
    repository = MusicRepository(database);
    await repository.synchronize(
      Stream.value([a, b, c]),
      source: 'android',
      isCurrent: () => true,
    );
  });

  tearDown(() => database.close());

  test(
    'playlist CRUD preserves duplicate occurrences and drag order',
    () async {
      final id = await repository.createPlaylist(
        'First',
        description: 'Ambient',
        trackIds: [a.id, b.id, a.id],
      );
      Future<PlaylistDetails> read() async =>
          (await repository.watchPlaylist(id, {a.id, b.id}).first)!;
      final initial = await read();
      expect(initial.entries.map((entry) => entry.track!.id), ['a', 'b', 'a']);
      final first = initial.entries.first.id;
      final second = initial.entries[1].id;
      final last = initial.entries.last.id;
      await repository.reorder(id, last, first);
      expect((await read()).entries.map((entry) => entry.id), [
        last,
        first,
        second,
      ]);
      await repository.removeEntry(id, first);
      await repository.updatePlaylist(id, title: '  After hours  ');
      final changed = await read();
      expect(changed.playlist.title, 'After hours');
      expect(changed.entries.map((entry) => entry.id), [last, second]);
      await repository.deletePlaylist(id);
      expect(await repository.watchPlaylist(id, {a.id, b.id}).first, isNull);
      expect(await database.select(database.playlistEntries).get(), isEmpty);
    },
  );

  test('favorites and listening time update from local tables', () async {
    await repository.toggleFavorite(a.id);
    expect(await repository.watchFavorites().first, {'a'});
    final play = await repository.recordPlay(a.id, 2000);
    await repository.recordListening(play, 4250);
    await repository.recordPlay(b.id, 1100);
    expect(await repository.watchRecent().first, ['b', 'a']);
    expect((await repository.watchStats().first).time.inMilliseconds, 5350);
    await repository.toggleFavorite(a.id);
    expect(await repository.watchFavorites().first, isEmpty);
  });

  test(
    'cancelled scan retains library and missing files preserve playlist entries',
    () async {
      final id = await repository.createPlaylist(
        'Saved',
        trackIds: [a.id, b.id],
      );
      final cancelled = repository.synchronize(
        Stream.value([b]),
        source: 'android',
        isCurrent: () => false,
      );
      await expectLater(cancelled, throwsA(isA<ScanCancelled>()));
      expect(
        (await repository.resolveTracks(['a', 'b', 'c'])).keys,
        unorderedEquals(['a', 'b', 'c']),
      );
      await repository.synchronize(
        Stream.value([b]),
        source: 'android',
        isCurrent: () => true,
      );
      expect((await repository.resolveTracks(['a', 'b'])).keys, ['b']);
      final detail = (await repository.watchPlaylist(id, {'a', 'b'}).first)!;
      expect(detail.entries.map((entry) => entry.track?.id), [null, 'b']);
      await repository.synchronize(
        Stream.value([a, b]),
        source: 'android',
        isCurrent: () => true,
      );
      expect(
        (await repository.watchPlaylist(id, {
          'a',
          'b',
        }).first)!.entries.first.track?.id,
        'a',
      );
    },
  );

  test(
    'filters, search syntax and sorting use actual track metadata',
    () async {
      final filtered = await repository
          .watchTracks(
            preferences: const Preferences(
              hideShort: true,
              excluded: {'Music/Ambient'},
            ),
            sort: TrackSort.duration,
          )
          .first;
      expect(filtered.map((track) => track.id), ['c']);
      final noAccess = await repository
          .watchTracks(preferences: const Preferences(), mediaAccess: false)
          .first;
      expect(noAccess, isEmpty);
      final unicode = await repository
          .watchTracks(preferences: const Preferences(), search: 'АЛЬФА NIGHT')
          .first;
      expect(unicode.map((track) => track.id), ['a']);
      final literal = await repository
          .watchTracks(preferences: const Preferences(), search: '100%')
          .first;
      expect(literal.map((track) => track.id), ['c']);
      final sorted = await repository
          .watchTracks(preferences: const Preferences(), sort: TrackSort.newest)
          .first;
      expect(sorted.map((track) => track.id), ['b', 'a', 'c']);
    },
  );

  test(
    'playlist export/import matches tracks in order and reports unavailable items',
    () async {
      final id = await repository.createPlaylist(
        'Export',
        trackIds: ['a', 'b', 'a'],
      );
      final exported = await repository.exportPlaylist(id);
      final result = await repository.importPlaylist(exported, [a]);
      expect(result.missing, 1);
      final imported = (await repository.watchPlaylist(result.id, {
        'a',
      }).first)!;
      expect(imported.entries.map((entry) => entry.track?.id), ['a', 'a']);
    },
  );

  test(
    'settings, queue index, shuffle order and repeat survive a database reopen',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'midnight-db-test',
      );
      try {
        final file = File('${directory.path}/music.sqlite');
        var stored = MusicDatabase(NativeDatabase(file));
        try {
          final repo = MusicRepository(stored);
          await repo.savePreferences(
            const Preferences(motion: MotionLevel.soft, excluded: {'Archive'}),
          );
          await repo.saveSession(
            const Session(
              queue: ['a', 'a', 'b'],
              index: 1,
              position: Duration(seconds: 31),
              repeat: RepeatSetting.one,
              shuffle: true,
              order: [1, 2, 0],
            ),
          );
        } finally {
          await stored.close();
        }
        stored = MusicDatabase(NativeDatabase(file));
        try {
          final repo = MusicRepository(stored);
          expect((await repo.readPreferences()).excluded, {'Archive'});
          expect((await repo.readPreferences()).motion, MotionLevel.soft);
          final restored = (await repo.readSession())!;
          expect(restored.queue, ['a', 'a', 'b']);
          expect(restored.index, 1);
          expect(restored.position.inSeconds, 31);
          expect(restored.repeat, RepeatSetting.one);
          expect(restored.shuffle, isTrue);
          expect(restored.order, [1, 2, 0]);
        } finally {
          await stored.close();
        }
      } finally {
        await directory.delete(recursive: true);
      }
    },
  );
}
