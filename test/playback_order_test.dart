import 'dart:math';

import 'package:audio_service/audio_service.dart';
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:athene/core/audio/playback_engine.dart';
import 'package:athene/core/audio/queue_order.dart';
import 'package:athene/core/database/database.dart';
import 'package:athene/core/database/music_repository.dart';
import 'package:athene/features/player/lyrics.dart';
import 'package:athene/shared/models/preferences.dart';

import 'support/fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'startup events and checkpoints leave the previous session intact',
    () async {
      final database = MusicDatabase(NativeDatabase.memory());
      final repository = MusicRepository(database);
      const session = Session(
        queue: ['a', 'b'],
        index: 1,
        position: Duration(seconds: 23),
        repeat: RepeatSetting.one,
        shuffle: true,
        order: [1, 0],
      );
      await repository.saveSession(session);
      final engine = PlaybackEngine(
        repository,
        const FakeMedia(),
        const Preferences(),
      );
      try {
        await engine.checkpoint();
        expect((await repository.readSession())!.toJson(), session.toJson());
        await repository.addImported([sample('a'), sample('b')]);
        await engine.restore(mediaAccess: true);
        expect(engine.frame.value.track?.id, 'b');
        expect(engine.frame.value.playing, isFalse);
        expect(engine.position, const Duration(seconds: 23));
        expect(engine.upcoming.value.map((entry) => entry.track.id), [
          'b',
          'a',
        ]);
      } finally {
        await engine.dispose();
        await database.close();
      }
    },
  );

  test(
    'shuffle keeps the current occurrence first and accepts reordered permutations',
    () {
      final order = PlaybackOrder(random: Random(21))
        ..insert(0, 6)
        ..shuffle(initialIndex: 2);
      expect(order.indices.first, 2);
      expect(order.indices, unorderedEquals([0, 1, 2, 3, 4, 5]));
      order.scheduledOrder = [3, 2, 1, 4, 5, 0];
      order.shuffle(initialIndex: 2);
      expect(order.indices, [3, 2, 1, 4, 5, 0]);
      order.insertionAfter = 2;
      order.insert(3, 1);
      expect(order.indices, [4, 2, 3, 1, 5, 6, 0]);
      order.appendInOrder = true;
      order.insert(7, 1);
      expect(order.indices.last, 7);
      order.removeRange(2, 4);
      expect(order.indices, [2, 1, 3, 4, 0, 5]);
    },
  );

  test(
    'Android media controls expose artwork, seeking and queue actions',
    () async {
      final previousPlatform = debugDefaultTargetPlatformOverride;
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = previousPlatform);

      final database = MusicDatabase(NativeDatabase.memory());
      addTearDown(database.close);
      final repository = MusicRepository(database);
      final first = sample('a', title: 'First track');
      final second = sample('b', title: 'Second track');
      final artwork = Uri.file('/athene-media-art.png');
      final engine = PlaybackEngine(
        repository,
        const FakeMedia(),
        const Preferences(),
        fallbackArtwork: artwork,
      );
      addTearDown(engine.dispose);
      await repository.addImported([first, second]);
      await repository.saveSession(
        Session(
          queue: [first.id, second.id],
          index: 0,
          position: Duration.zero,
          repeat: RepeatSetting.off,
          shuffle: false,
        ),
      );
      await engine.restore(mediaAccess: true);

      expect(engine.mediaItem.value?.title, first.title);
      expect(engine.mediaItem.value?.duration, first.duration);
      expect(engine.mediaItem.value?.artUri, artwork);
      expect(
        engine.playbackState.value.systemActions,
        contains(MediaAction.seek),
      );
      final actions = engine.playbackState.value.controls;
      expect(
        actions,
        containsAll([MediaControl.play, MediaControl.skipToNext]),
      );
      expect(
        actions.map((control) => control.customAction?.name),
        containsAll(['athene.shuffle', 'athene.repeat']),
      );

      await engine.seek(const Duration(seconds: 45));
      expect(
        engine.playbackState.value.updatePosition,
        const Duration(seconds: 45),
      );
      await engine.skipToNext();
      expect(engine.mediaItem.value?.title, second.title);
      expect(
        engine.playbackState.value.controls,
        isNot(contains(MediaControl.skipToNext)),
      );
      await engine.skipToPrevious();
      expect(engine.mediaItem.value?.title, first.title);

      await engine.customAction('athene.shuffle');
      expect(
        engine.playbackState.value.shuffleMode,
        AudioServiceShuffleMode.all,
      );
      await engine.customAction('athene.repeat');
      expect(engine.playbackState.value.repeatMode, AudioServiceRepeatMode.all);
    },
  );

  test(
    'restoring duplicates preserves the selected occurrence across missing files',
    () {
      final a = sample('a');
      final b = sample('b');
      const session = Session(
        queue: ['a', 'missing', 'a', 'b'],
        index: 2,
        position: Duration(seconds: 19),
        repeat: RepeatSetting.all,
        shuffle: true,
        order: [2, 1, 3, 0],
      );
      final restored = restoreQueue(session, {'a': a, 'b': b});
      expect(restored.tracks, [a, a, b]);
      expect(restored.index, 1);
      expect(restored.position.inSeconds, 19);
      expect(restored.order, [1, 2, 0]);
      final removed = restoreQueue(session, {'b': b});
      expect(removed.index, 0);
      expect(removed.position, Duration.zero);
    },
  );

  test('LRC supports multiple stamps, offset, and silent lead-in', () {
    final lines = parseLrc(
      '[offset:-250]\n[00:01.5][01:03.09]First\n[00:02.123]Second\n[ar:Artist]',
    );
    expect(lines.map((line) => line.time.inMilliseconds), [1250, 1873, 62840]);
    expect(currentLyric(lines, const Duration(seconds: 1)), -1);
    expect(currentLyric(lines, const Duration(seconds: 2)), 1);
    expect(lines.last.text, 'First');
  });
}
