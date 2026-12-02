import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:athene/app/app.dart';
import 'package:athene/app/providers.dart';
import 'package:athene/app/runtime.dart';
import 'package:athene/core/audio/playback_engine.dart';
import 'package:athene/core/database/database.dart';
import 'package:athene/core/database/music_repository.dart';
import 'package:athene/features/library/collection_screen.dart';
import 'package:athene/features/player/mini_player.dart';
import 'package:athene/features/player/now_playing_screen.dart';
import 'package:athene/features/player/player_controls.dart';
import 'package:athene/shared/models/music.dart';
import 'package:athene/shared/models/preferences.dart';
import 'package:athene/shared/widgets/common.dart';
import 'package:athene/shared/widgets/track_tile.dart';

import 'support/fixtures.dart';

void main() {
  late MusicDatabase database;
  late MusicRepository repository;
  late PlaybackEngine player;
  late MidnightRuntime runtime;

  setUp(() {
    const media = FakeMedia();
    const prefs = Preferences(introSeen: true);
    database = MusicDatabase(NativeDatabase.memory());
    repository = MusicRepository(database);
    player = PlaybackEngine(repository, media, prefs);
    runtime = MidnightRuntime(repository, media, player, prefs, true);
  });

  tearDown(() async {
    await player.dispose();
    await database.close();
  });

  Widget wrap(Widget child) => ProviderScope(
    overrides: [runtimeProvider.overrideWithValue(runtime)],
    child: MaterialApp(home: Scaffold(body: child)),
  );

  testWidgets('empty state exposes an actionable button', (tester) async {
    var used = false;
    await tester.pumpWidget(
      wrap(
        EmptyLibraryState(
          icon: Icons.music_off,
          title: 'No tracks',
          message: 'Import a file',
          actionLabel: 'Import',
          onAction: () => used = true,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Import'));
    expect(used, true);
  });

  testWidgets('track row tap and play/pause morph have working controls', (
    tester,
  ) async {
    final track = sample('a', title: 'Nocturne');
    var selected = false;
    var playing = false;
    await tester.pumpWidget(
      wrap(
        StatefulBuilder(
          builder: (context, setState) => Column(
            children: [
              TrackTile(track: track, onPlay: () => selected = true),
              PlayPauseButton(
                playing: playing,
                onPressed: () => setState(() => playing = !playing),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Nocturne'));
    expect(selected, true);
    player.frame.value = PlayerFrame(current: QueueTrack(1, track));
    await tester.pumpAndSettle();
    expect(find.byType(EqualizerIndicator), findsOneWidget);
    await tester.tap(find.byTooltip('Play'));
    await tester.pump(const Duration(milliseconds: 60));
    expect(find.byTooltip('Pause'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('the waveform exposes accessible seek values', (tester) async {
    final track = sample('seek');
    await tester.runAsync(() async {
      await repository.addImported([track]);
      await repository.saveSession(
        Session(
          queue: [track.id],
          index: 0,
          position: const Duration(seconds: 9),
          repeat: RepeatSetting.off,
          shuffle: false,
        ),
      );
      await player.restore(mediaAccess: true);
    });
    final semantics = tester.ensureSemantics();
    try {
      await tester.pumpWidget(wrap(const NowPlayingScreen()));
      await _pumpDatabase(tester);
      final node = tester.getSemantics(
        find.bySemanticsLabel('Playback position. Decorative waveform.'),
      );
      expect(node.getSemanticsData().value, '0:09 / 4:00');
      expect(node.getSemanticsData().increasedValue, '0:14 / 4:00');
      expect(node.getSemanticsData().decreasedValue, '0:04 / 4:00');
      expect(tester.takeException(), isNull);
    } finally {
      semantics.dispose();
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 1));
    }
  });

  testWidgets('mini player appears when a current track becomes available', (
    tester,
  ) async {
    final track = sample('a', title: 'Violet');
    await tester.pumpWidget(wrap(const MiniPlayer()));
    await tester.pump();
    expect(find.text('Violet'), findsNothing);
    player.frame.value = PlayerFrame(
      current: QueueTrack(1, track),
      canAdvance: true,
    );
    await tester.pumpAndSettle();
    expect(find.text('Violet'), findsOneWidget);
    expect(find.byTooltip('Play'), findsOneWidget);
    expect(find.byTooltip('Next track'), findsOneWidget);
  });

  testWidgets('playlist screen exposes editing and retained tracks', (
    tester,
  ) async {
    final track = sample('a', title: 'After dark');
    final playlist = await tester.runAsync(() async {
      await repository.addImported([track]);
      return repository.createPlaylist('Night drive', trackIds: [track.id]);
    });
    await tester.pumpWidget(
      wrap(CollectionScreen(kind: CollectionKind.playlist, id: '$playlist')),
    );
    await _pumpDatabase(tester);
    expect(find.text('Night drive'), findsOneWidget);
    expect(find.text('After dark'), findsOneWidget);
    expect(find.byTooltip('Add tracks'), findsOneWidget);
    expect(find.byTooltip('Playlist options'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
  });

  testWidgets('bottom navigation switches tabs and returns to the library', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [runtimeProvider.overrideWithValue(runtime)],
        child: const MidnightApp(),
      ),
    );
    await _pumpDatabase(tester);
    await tester.tap(find.text('Library').last);
    await _pumpDatabase(tester);
    expect(find.text('Songs'), findsOneWidget);
    await tester.tap(find.text('Search').last);
    await _pumpDatabase(tester);
    expect(find.byType(TextField), findsOneWidget);
    await tester.tap(find.text('Library').last);
    await _pumpDatabase(tester);
    expect(find.text('Songs'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
  });

  testWidgets('home switches themes and saves the selection', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [runtimeProvider.overrideWithValue(runtime)],
        child: const MidnightApp(),
      ),
    );
    await _pumpDatabase(tester);

    final toLight = find.byTooltip('Switch to light theme');
    final toDark = find.byTooltip('Switch to dark theme');
    Color? shortcutTextColor() =>
        DefaultTextStyle.of(tester.element(find.text('Favorites'))).style.color;
    expect(Theme.of(tester.element(toLight)).colorScheme.surface, Colors.black);
    expect(shortcutTextColor(), Colors.white);

    await tester.tap(toLight);
    await _pumpDatabase(tester);
    expect(Theme.of(tester.element(toDark)).colorScheme.surface, Colors.white);
    expect(shortcutTextColor(), Colors.black);
    final saved = await tester.runAsync(repository.readPreferences);
    expect(saved?.appearance, Appearance.light);

    await tester.tap(toDark);
    await _pumpDatabase(tester);
    expect(Theme.of(tester.element(toLight)).brightness, Brightness.dark);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
  });
}

Future<void> _pumpDatabase(WidgetTester tester) async {
  for (var step = 0; step < 8; step++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 90));
  }
}
