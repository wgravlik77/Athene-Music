import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import '../../shared/models/music.dart';

abstract class LocalMedia {
  bool get scansDevice;
  Stream<void> get changes;
  Future<bool> permission();
  Future<bool> requestPermission();
  Future<void> openSettings();
  Stream<List<Track>> scan();
  Future<String?> artwork(Track track, int size);
  Future<int> cacheSize();
  Future<void> clearCache();
  Future<List<Track>> importAudio();
}

class DeviceMedia implements LocalMedia {
  static const _channel = MethodChannel('midnight/media');
  static const _events = EventChannel('midnight/media_changes');

  @override
  bool get scansDevice => Platform.isAndroid;
  @override
  Stream<void> get changes => scansDevice
      ? _events.receiveBroadcastStream().map((_) {})
      : const Stream.empty();
  @override
  Future<bool> permission() async =>
      !scansDevice ||
      (await _channel.invokeMethod<bool>('permission') ?? false);
  @override
  Future<bool> requestPermission() async =>
      !scansDevice ||
      (await _channel.invokeMethod<bool>('requestPermission') ?? false);
  @override
  Future<void> openSettings() => _channel.invokeMethod<void>('settings');

  @override
  Stream<List<Track>> scan() async* {
    if (!scansDevice) return;
    final volumes = await _channel.invokeListMethod<String>('volumes') ?? [];
    for (final volume in volumes) {
      var after = 0;
      var done = false;
      while (!done) {
        final page = (await _channel.invokeMapMethod<String, Object?>('scan', {
          'volume': volume,
          'after': after,
        }))!;
        final tracks = (page['rows'] as List)
            .cast<Map<Object?, Object?>>()
            .map(Track.fromMedia)
            .toList();
        yield tracks;
        final next = page['after'] as int;
        done = page['done'] as bool;
        if (!done && next <= after) {
          throw StateError('The Android media index did not advance.');
        }
        after = next;
      }
    }
  }

  @override
  Future<String?> artwork(Track track, int size) async {
    if (!scansDevice) return null;
    try {
      return await _channel.invokeMethod<String>('artwork', {
        'uri': track.uri,
        'reference': track.artworkReference,
        'size': size,
        'version': track.lastModified,
      });
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  @override
  Future<int> cacheSize() async =>
      scansDevice ? await _channel.invokeMethod<int>('cacheSize') ?? 0 : 0;

  @override
  Future<void> clearCache() async {
    if (scansDevice) await _channel.invokeMethod<void>('clearCache');
  }

  @override
  Future<List<Track>> importAudio() async {
    final selection = await FilePicker.pickFiles(type: FileType.audio);
    if (selection.isEmpty) return [];
    final directory = await getApplicationSupportDirectory();
    final imports = Directory('${directory.path}/imports');
    await imports.create(recursive: true);
    final tracks = <Track>[];
    Object? failure;
    for (final (index, picked) in selection.indexed) {
      final name = picked.name.replaceAll(RegExp(r'[/\\:\x00-\x1f]'), '_');
      final copy = File(
        '${imports.path}/${DateTime.now().microsecondsSinceEpoch}.${index}_$name',
      );
      try {
        final writer = copy.openWrite();
        try {
          await writer.addStream(picked.readAsByteStream());
        } finally {
          await writer.close();
        }
        if (scansDevice) {
          final metadata = (await _channel.invokeMapMethod<Object?, Object?>(
            'inspectImport',
            {'path': copy.path},
          ))!;
          tracks.add(Track.fromMedia(metadata));
        } else {
          final now = DateTime.now().millisecondsSinceEpoch;
          tracks.add(
            Track(
              id: 'import:${copy.uri.pathSegments.last}',
              sourceId: 'import',
              uri: copy.uri.toString(),
              title: name.replaceFirst(RegExp(r'\.[^.]+$'), ''),
              folder: 'Imported',
              dateAdded: now,
              lastModified: now,
            ),
          );
        }
      } catch (error) {
        failure = error;
        if (await copy.exists()) await copy.delete();
      }
    }
    if (tracks.isEmpty && failure != null) throw failure;
    return tracks;
  }
}
