import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import '../core/audio/playback_engine.dart';
import '../core/database/database.dart';
import '../core/database/music_repository.dart';
import '../core/platform/local_media.dart';
import '../shared/models/preferences.dart';

class MidnightRuntime {
  MidnightRuntime(
    this.repository,
    this.media,
    this.player,
    this.preferences,
    this.mediaAccess,
  );

  final MusicRepository repository;
  final LocalMedia media;
  final PlaybackEngine player;
  final Preferences preferences;
  final bool mediaAccess;

  static Future<MidnightRuntime> open() async {
    final repository = MusicRepository(
      MusicDatabase(
        driftDatabase(
          name: 'midnight',
          native: const DriftNativeOptions(
            databaseDirectory: getApplicationSupportDirectory,
          ),
        ),
      ),
    );
    PlaybackEngine? player;
    try {
      final preferences = await repository.readPreferences();
      final media = DeviceMedia();
      final permission = await media.permission();
      player = PlaybackEngine(
        repository,
        media,
        preferences,
        fallbackArtwork: Platform.isAndroid || Platform.isIOS
            ? await _prepareMediaArtwork()
            : null,
      );
      final handler = player;
      if (Platform.isAndroid || Platform.isIOS) {
        await AudioService.init<PlaybackEngine>(
          builder: () => handler,
          config: const AudioServiceConfig(
            androidNotificationChannelId: 'com.beks.midnight_audio.playback',
            androidNotificationChannelName: 'Athene playback',
            androidNotificationChannelDescription:
                'Playback controls for the lock screen and notifications',
            androidNotificationIcon: 'drawable/ic_notification',
            androidStopForegroundOnPause: false,
            androidShowNotificationBadge: false,
          ),
        );
        await handler.configure();
        await handler.restore(mediaAccess: permission);
      }
      return MidnightRuntime(
        repository,
        media,
        handler,
        preferences,
        permission,
      );
    } catch (_) {
      await player?.dispose();
      await repository.database.close();
      rethrow;
    }
  }

  static Future<Uri?> _prepareMediaArtwork() async {
    try {
      final directory = await getTemporaryDirectory();
      final art = File('${directory.path}/athene-media-art.png');
      final data = await rootBundle.load(
        'assets/branding/athene-media-art.png',
      );
      await art.writeAsBytes(
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
        flush: true,
      );
      return art.uri;
    } catch (error) {
      debugPrint('Athene media artwork: $error');
      return null;
    }
  }
}

String displayError(Object error) => switch (error) {
  PlatformException(:final message) =>
    message ?? 'The device could not complete this action.',
  FormatException(:final message) => message,
  ArgumentError(:final message) =>
    message?.toString() ?? 'Check the information you entered.',
  _ => 'Something went wrong. Please try again.',
};
