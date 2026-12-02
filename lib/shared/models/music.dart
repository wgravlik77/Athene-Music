import 'package:flutter/foundation.dart';

@immutable
class Track {
  const Track({
    required this.id,
    required this.sourceId,
    required this.uri,
    required this.title,
    this.artist = '',
    this.album = '',
    this.albumId = '',
    this.durationMs = 0,
    this.trackNumber = 0,
    this.year = 0,
    this.genre = '',
    this.artworkReference = '',
    this.dateAdded = 0,
    this.lastModified = 0,
    this.folder = '',
  });

  factory Track.fromMedia(Map<Object?, Object?> data) {
    String string(String key) => data[key] as String? ?? '';
    int number(String key) => data[key] as int? ?? 0;
    return Track(
      id: string('id'),
      sourceId: string('sourceId'),
      uri: string('uri'),
      title: string('title'),
      artist: string('artist'),
      album: string('album'),
      albumId: string('albumId'),
      durationMs: number('duration'),
      trackNumber: number('trackNumber'),
      year: number('year'),
      genre: string('genre'),
      artworkReference: string('artwork'),
      dateAdded: number('dateAdded'),
      lastModified: number('lastModified'),
      folder: string('folder'),
    );
  }

  final String id, sourceId, uri, title, artist, album, albumId, genre;
  final String artworkReference, folder;
  final int durationMs, trackNumber, year, dateAdded, lastModified;
  Duration get duration => Duration(milliseconds: durationMs);
  String get artistLabel => artist.isEmpty ? 'Unknown artist' : artist;
  String get albumLabel => album.isEmpty ? 'Unknown album' : album;
}

enum TrackSort { title, artist, album, newest, duration }

enum CollectionKind { album, artist, folder, favorites, recent, playlist }

class MusicGroup {
  const MusicGroup(
    this.kind,
    this.id,
    this.title,
    this.subtitle,
    this.tracks, {
    this.customArtwork,
  });
  final CollectionKind kind;
  final String id, title, subtitle;
  final List<Track> tracks;
  final String? customArtwork;
  Track? get cover => tracks.firstOrNull;
  Duration get duration =>
      tracks.fold(Duration.zero, (sum, track) => sum + track.duration);
  String get key => '${kind.name}:$id';
}

String clockLabel(Duration duration) {
  final seconds = duration.inSeconds.clamp(0, 99999999);
  final hours = seconds ~/ 3600;
  final minutes = (seconds ~/ 60 % 60).toString().padLeft(
    hours > 0 ? 2 : 1,
    '0',
  );
  final remainder = (seconds % 60).toString().padLeft(2, '0');
  return hours > 0 ? '$hours:$minutes:$remainder' : '$minutes:$remainder';
}

String trackCount(int count) => '$count ${count == 1 ? 'track' : 'tracks'}';

List<MusicGroup> groupTracks(List<Track> tracks, CollectionKind kind) {
  final buckets = <String, List<Track>>{};
  for (final track in tracks) {
    final key = switch (kind) {
      CollectionKind.album =>
        track.albumId.isEmpty || track.albumId.endsWith(':0')
            ? '${track.albumLabel}\u0000${track.artistLabel}'
            : track.albumId,
      CollectionKind.artist => track.artistLabel,
      CollectionKind.folder => track.folder,
      _ => throw ArgumentError.value(kind),
    };
    (buckets[key] ??= []).add(track);
  }
  return buckets.entries.map((entry) {
      final tracks = entry.value;
      final first = tracks.first;
      final title = switch (kind) {
        CollectionKind.album => first.albumLabel,
        CollectionKind.folder =>
          entry.key.split('/').where((part) => part.isNotEmpty).lastOrNull ??
              'Shared storage',
        _ => entry.key,
      };
      if (kind == CollectionKind.album) {
        tracks.sort((a, b) {
          final left = a.trackNumber == 0 ? 999999 : a.trackNumber;
          final right = b.trackNumber == 0 ? 999999 : b.trackNumber;
          final byNumber = left.compareTo(right);
          return byNumber == 0
              ? a.title.toLowerCase().compareTo(b.title.toLowerCase())
              : byNumber;
        });
      }
      final artists = kind == CollectionKind.album
          ? tracks.map((track) => track.artistLabel).toSet()
          : <String>{};
      return MusicGroup(kind, entry.key, title, switch (kind) {
        CollectionKind.album =>
          artists.length == 1 ? artists.first : 'Various artists',
        CollectionKind.folder => entry.key,
        _ => trackCount(tracks.length),
      }, tracks);
    }).toList()
    ..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
}
