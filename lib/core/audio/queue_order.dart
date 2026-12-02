import 'package:just_audio/just_audio.dart';

import '../../shared/models/music.dart';
import '../../shared/models/preferences.dart';

typedef RestoredQueue = ({
  List<Track> tracks,
  int index,
  Duration position,
  List<int> order,
});

RestoredQueue restoreQueue(Session session, Map<String, Track> available) {
  final tracks = <Track>[];
  final oldToNew = <int, int>{};
  for (final (oldIndex, id) in session.queue.indexed) {
    final track = available[id];
    if (track == null) continue;
    oldToNew[oldIndex] = tracks.length;
    tracks.add(track);
  }
  final nextIndex = oldToNew.keys
      .where((index) => index >= session.index)
      .firstOrNull;
  final restored = oldToNew[session.index];
  return (
    tracks: tracks,
    index: restored ?? oldToNew[nextIndex] ?? 0,
    position: restored == null ? Duration.zero : session.position,
    order: [for (final previous in session.order) ?oldToNew[previous]],
  );
}

class PlaybackOrder extends DefaultShuffleOrder {
  PlaybackOrder({super.random});

  List<int>? scheduledOrder;
  int? insertionAfter;
  bool appendInOrder = false;

  @override
  void shuffle({int? initialIndex}) {
    final desired = scheduledOrder;
    scheduledOrder = null;
    if (desired != null &&
        desired.length == indices.length &&
        desired.toSet().length == indices.length &&
        desired.every((value) => value >= 0 && value < indices.length)) {
      indices
        ..clear()
        ..addAll(desired);
    } else {
      super.shuffle(initialIndex: initialIndex);
    }
  }

  @override
  void insert(int index, int count) {
    final after = insertionAfter;
    insertionAfter = null;
    final append = appendInOrder;
    appendInOrder = false;
    if (after == null && !append) {
      super.insert(index, count);
      return;
    }
    for (var i = 0; i < indices.length; i++) {
      if (indices[i] >= index) indices[i] += count;
    }
    final previous = after == null
        ? null
        : (after >= index ? after + count : after);
    final position = previous == null
        ? indices.length
        : indices.indexOf(previous) + 1;
    indices.insertAll(
      position,
      List.generate(count, (offset) => index + offset),
    );
  }
}
