import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:athene/app/app.dart';
import 'package:athene/app/providers.dart';
import 'package:athene/app/runtime.dart';
import 'package:athene/features/library/library_screen.dart';
import 'package:athene/features/player/mini_player.dart';
import 'package:athene/shared/widgets/track_tile.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'MediaStore playback, next, seek, playlist and persisted session',
    (tester) async {
      final runtime = await MidnightRuntime.open();
      await tester.pumpWidget(
        MidnightBootstrap(initialize: () async => runtime),
      );
      await _wait(
        tester,
        () =>
            find.text('Continue without scanning').evaluate().isNotEmpty ||
            find.text('Library').evaluate().isNotEmpty,
      );
      if (find.text('Continue without scanning').evaluate().isNotEmpty) {
        await tester.tap(find.text('Continue without scanning'));
        await _wait(tester, () => find.text('Library').evaluate().isNotEmpty);
      }
      await tester.tap(find.text('Library').last);
      await _wait(
        tester,
        () => find.byType(LibraryScreen).evaluate().isNotEmpty,
      );
      final provider = ProviderScope.containerOf(
        tester.element(find.byType(LibraryScreen)),
      );
      expect(
        runtime.mediaAccess,
        isTrue,
        reason:
            'Grant READ_MEDIA_AUDIO and index both WAV fixtures before running.',
      );
      await provider.read(libraryStatusProvider.notifier).scan();
      final firstRow = find.widgetWithText(TrackTile, 'Midnight Test A');
      await _wait(tester, () => firstRow.evaluate().isNotEmpty);
      await tester.tap(firstRow);
      await _wait(
        tester,
        () =>
            runtime.player.frame.value.playing &&
            runtime.player.position.inMilliseconds > 150,
      );

      final mini = find.byType(MiniPlayer);
      await tester.tap(
        find.descendant(of: mini, matching: find.text('Midnight Test A')),
      );
      await _wait(tester, () => find.text('NOW PLAYING').evaluate().isNotEmpty);
      await tester.pump(const Duration(milliseconds: 500));
      await runtime.player.seek(const Duration(seconds: 6));
      await _wait(tester, () => runtime.player.position.inSeconds >= 6);
      await tester.tap(find.byTooltip('Next track').last);
      await _wait(
        tester,
        () => runtime.player.frame.value.track?.title == 'Midnight Test B',
      );

      final track = runtime.player.frame.value.track!;
      await runtime.player.pause();
      await runtime.player.checkpoint();
      final stored = (await runtime.repository.readSession())!;
      expect(stored.currentTrackId, track.id);
      expect(stored.queue.length, greaterThanOrEqualTo(2));
      expect(runtime.player.frame.value.playing, isFalse);

      await tester.tap(find.byTooltip('Collapse player'));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(find.text('Home').last);
      await _wait(
        tester,
        () => find.text('New playlist').evaluate().isNotEmpty,
      );
      await tester.pump(const Duration(milliseconds: 250));
      await tester.tap(find.text('New playlist').first);
      await _wait(
        tester,
        () => find.byType(TextFormField).evaluate().isNotEmpty,
      );
      await tester.enterText(
        find.byType(TextFormField).first,
        'Integration midnight',
      );
      await tester.tap(find.text('Save'));
      await _wait(
        tester,
        () => find.byTooltip('Add tracks').evaluate().isNotEmpty,
      );
      await tester.pump(const Duration(milliseconds: 450));
      await tester.tap(find.byTooltip('Add tracks'));
      final selection = find.widgetWithText(CheckboxListTile, track.title);
      await _wait(tester, () => selection.evaluate().isNotEmpty);
      await tester.pump(const Duration(milliseconds: 450));
      await tester.tap(selection);
      await tester.pump();
      await tester.tap(find.text('Add 1'));

      final playlist = (await runtime.repository.watchPlaylists().first)
          .firstWhere((row) => row.title == 'Integration midnight');
      await _wait(
        tester,
        () => find.widgetWithText(TrackTile, track.title).evaluate().isNotEmpty,
      );
      final details = (await runtime.repository.watchPlaylist(playlist.id, {
        track.id,
      }).first)!;
      expect(details.entries.single.track?.id, track.id);
      await runtime.repository.deletePlaylist(playlist.id);
    },
    skip: !Platform.isAndroid,
  );
}

Future<void> _wait(WidgetTester tester, bool Function() condition) async {
  for (var attempt = 0; attempt < 100; attempt++) {
    if (condition()) return;
    await tester.pump(const Duration(milliseconds: 120));
  }
  fail('The expected Android playback state was not reached.');
}
