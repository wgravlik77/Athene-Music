import 'package:athene/core/platform/local_media.dart';
import 'package:athene/shared/models/music.dart';

Track sample(
  String id, {
  String? title,
  String artist = 'Aster',
  String folder = 'Music',
  int durationMs = 240000,
  int added = 0,
  String genre = 'Ambient',
}) => Track(
  id: id,
  sourceId: 'android',
  uri: 'content://media/external/audio/media/$id',
  title: title ?? 'Track $id',
  artist: artist,
  album: 'Night signals',
  albumId: 'album',
  durationMs: durationMs,
  dateAdded: added,
  genre: genre,
  folder: folder,
);

class FakeMedia implements LocalMedia {
  const FakeMedia({this.granted = true});
  final bool granted;
  @override
  bool get scansDevice => false;
  @override
  Stream<void> get changes => const Stream.empty();
  @override
  Future<bool> permission() async => granted;
  @override
  Future<bool> requestPermission() async => granted;
  @override
  Future<void> openSettings() async {}
  @override
  Stream<List<Track>> scan() => const Stream.empty();
  @override
  Future<String?> artwork(Track track, int size) async => null;
  @override
  Future<int> cacheSize() async => 0;
  @override
  Future<void> clearCache() async {}
  @override
  Future<List<Track>> importAudio() async => [];
}
