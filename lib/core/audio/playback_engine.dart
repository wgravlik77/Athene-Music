import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:synchronized/synchronized.dart';

import '../../shared/models/music.dart';
import '../../shared/models/preferences.dart';
import '../database/music_repository.dart';
import '../platform/local_media.dart';
import 'queue_order.dart';

class QueueTrack {
  const QueueTrack(this.token, this.track);
  final int token;
  final Track track;
}

class PlayerFrame {
  const PlayerFrame({
    this.current,
    this.playing = false,
    this.loading = false,
    this.shuffle = false,
    this.repeat = RepeatSetting.off,
    this.direction = 1,
    this.canAdvance = false,
  });
  final QueueTrack? current;
  Track? get track => current?.track;
  final bool playing, loading, shuffle, canAdvance;
  final RepeatSetting repeat;
  final int direction;
}

class PlaybackEngine extends BaseAudioHandler with QueueHandler, SeekHandler {
  PlaybackEngine(
    this.repository,
    this.media,
    this.preferences, {
    this.fallbackArtwork,
  }) : _player = AudioPlayer(handleInterruptions: false) {
    _subscriptions.addAll([
      _player.playerStateStream.listen((_) => _onEngineUpdate()),
      _player.currentIndexStream.distinct().listen((_) => _onEngineUpdate()),
      _player.durationStream.distinct().listen((_) => _onEngineUpdate()),
      _player.errorStream.listen(_onDecodeError),
    ]);
  }

  final MusicRepository repository;
  final LocalMedia media;
  final Uri? fallbackArtwork;
  Preferences preferences;
  final AudioPlayer _player;
  final Lock _commands = Lock();
  final _subscriptions = <StreamSubscription<dynamic>>[];
  final frame = ValueNotifier(const PlayerFrame());
  final upcoming = ValueNotifier<List<QueueTrack>>(const []);
  final sleepDeadline = ValueNotifier<DateTime?>(null);
  final errors = StreamController<String>.broadcast();
  final _listening = Stopwatch();
  List<QueueTrack> _entries = [];
  PlaybackOrder _order = PlaybackOrder();
  AudioSession? _session;
  bool _handlingCommand = false;
  bool _shuffle = false;
  RepeatSetting _repeat = RepeatSetting.off;
  int _direction = 1, _sequence = 0, _epoch = 0;
  int? _historyId;
  QueueTrack? _historyTrack;
  QueueTrack? _publishedTrack;
  Duration _publishedDuration = Duration.zero;
  Uri? _publishedArtwork;
  bool _resumeAfterFocus = false;
  bool _interrupted = false;
  bool _disposed = false;
  bool _publishScheduled = false;
  bool _ownsPlaybackSession = false;
  Timer? _checkpoint, _sleep;
  final _failed = <int>{};
  Duration _pausedPosition = Duration.zero;

  Stream<PlayerFrame> get frames => Stream.multi((controller) {
    void emit() => controller.add(frame.value);
    frame.addListener(emit);
    controller.onCancel = () => frame.removeListener(emit);
    emit();
  });

  Stream<Duration> get positions => Stream.multi((controller) {
    Timer? timer;
    var last = const Duration(microseconds: -1);
    void emit() {
      final value = position;
      if (value != last) {
        last = value;
        controller.add(value);
      }
    }

    final subscription = playbackState.listen((state) {
      emit();
      if (state.playing &&
          state.processingState == AudioProcessingState.ready) {
        timer ??= Timer.periodic(
          const Duration(milliseconds: 90),
          (_) => emit(),
        );
      } else {
        timer?.cancel();
        timer = null;
      }
    });
    controller.onCancel = () async {
      timer?.cancel();
      await subscription.cancel();
    };
  });
  Duration get position => _player.processingState == ProcessingState.idle
      ? _pausedPosition
      : _player.position;
  Duration get duration {
    final measured = _player.duration;
    return measured != null && measured > Duration.zero
        ? measured
        : _current?.track.duration ?? Duration.zero;
  }

  QueueTrack? get _current {
    final index = _player.currentIndex;
    return index != null && index >= 0 && index < _entries.length
        ? _entries[index]
        : null;
  }

  Future<void> configure() async {
    final session = _session = await AudioSession.instance;
    await session.configure(_audioConfiguration);
    _subscriptions.addAll([
      session.interruptionEventStream.listen(_onInterruption),
      session.becomingNoisyEventStream.listen((_) => unawaited(pause())),
    ]);
  }

  AudioSessionConfiguration get _audioConfiguration =>
      const AudioSessionConfiguration.music().copyWith(
        androidWillPauseWhenDucked:
            preferences.interruption == InterruptionMode.pause,
      );

  Future<void> applyPreferences(Preferences next) =>
      _commands.synchronized(() async {
        final focusChanged = preferences.interruption != next.interruption;
        preferences = next;
        if (focusChanged) await _session?.configure(_audioConfiguration);
      });

  Future<void> restore({required bool mediaAccess}) => _run(() async {
    if (!preferences.resume || _entries.isNotEmpty) return;
    final session = await repository.readSession();
    if (session == null) return;
    _shuffle = session.shuffle;
    _repeat = session.repeat;
    if (!mediaAccess && session.queue.any((id) => id.startsWith('android:'))) {
      return;
    }
    final available = await repository.resolveTracks(
      session.queue,
      mediaAccess: mediaAccess,
    );
    final restored = restoreQueue(session, available);
    if (restored.tracks.isEmpty) return;
    _pausedPosition = restored.position;
    await _replace(
      restored.tracks,
      restored.index,
      position: restored.position,
      order: restored.order,
      preload: false,
    );
  }, persist: false);

  Future<void> _run(Future<void> Function() action, {bool persist = true}) =>
      _commands.synchronized(() async {
        if (_disposed) return;
        _handlingCommand = true;
        try {
          await action();
        } catch (error, stack) {
          _report(error, stack);
          _reconcileEntries();
        } finally {
          _handlingCommand = false;
          _publish();
          await _recordState();
          if (persist) await _saveSafely();
        }
      });

  void _reconcileEntries() {
    final sources = _player.sequence;
    final byToken = {for (final entry in _entries) entry.token: entry};
    _entries = [
      for (final source in sources)
        if (source.tag case final QueueTrack tagged)
          byToken[tagged.token] ?? tagged,
    ];
  }

  void _report(Object error, [StackTrace? stack]) {
    if (!_disposed) {
      errors.add(
        error is PlayerException
            ? 'This audio file could not be played. It may have moved or use an unsupported codec.'
            : 'Playback could not complete. Please try again.',
      );
    }
    debugPrint('Athene: $error');
    if (stack != null) debugPrintStack(stackTrace: stack, maxFrames: 6);
  }

  AudioSource _source(QueueTrack entry) {
    final uri = Uri.parse(entry.track.uri);
    if (uri.scheme != 'content' && uri.scheme != 'file') {
      throw const FormatException('Only local audio URIs are supported.');
    }
    return AudioSource.uri(uri, tag: entry);
  }

  Future<void> _replace(
    List<Track> tracks,
    int index, {
    Duration position = Duration.zero,
    List<int> order = const [],
    bool preload = true,
  }) async {
    _epoch++;
    _failed.clear();
    final entries = tracks
        .map((track) => QueueTrack(_sequence++, track))
        .toList();
    final sources = entries.map(_source).toList();
    _entries = entries;
    _ownsPlaybackSession = true;
    _order = PlaybackOrder()..scheduledOrder = order.isEmpty ? null : order;
    await _player.setAudioSources(
      sources,
      initialIndex: index,
      initialPosition: position,
      shuffleOrder: _order,
      preload: preload,
    );
    if (!preload) {
      await _player.seek(position, index: index);
      await _player.currentIndexStream.firstWhere(
        (current) => current == index,
      );
    }
    if (order.isNotEmpty) {
      _order.scheduledOrder = order;
      await _player.shuffle();
    }
    await _player.setLoopMode(_loopMode);
    await _player.setShuffleModeEnabled(_shuffle);
  }

  Future<void> playTracks(List<Track> tracks, {int index = 0, bool? shuffle}) =>
      _run(() async {
        if (tracks.isEmpty || index < 0 || index >= tracks.length) return;
        _shuffle = shuffle ?? _shuffle;
        _direction = 1;
        _pausedPosition = Duration.zero;
        try {
          await _replace(tracks, index);
        } on PlayerException catch (error) {
          _report(error);
          final entry = _entries[index];
          _failed.add(entry.token);
          if (!await _recover(index)) return;
        }
        _startPlaying();
      });

  void _startPlaying() {
    if (_current == null) return;
    final requestedEpoch = _epoch;
    unawaited(
      _player.play().catchError((Object error, StackTrace stack) {
        if (_epoch == requestedEpoch) _report(error, stack);
      }),
    );
  }

  @override
  Future<void> play() => _run(() async {
    _resumeAfterFocus = false;
    if (_current == null) return;
    if (_player.processingState == ProcessingState.completed) {
      await _player.seek(Duration.zero, index: _player.currentIndex);
    }
    _startPlaying();
  });

  @override
  Future<void> pause() => _run(() async {
    _resumeAfterFocus = false;
    _pausedPosition = position;
    await _player.pause();
  });

  @override
  Future<void> stop() => _run(() async {
    _resumeAfterFocus = false;
    _pausedPosition = position;
    await _player.stop();
    await _session?.setActive(false);
  });

  @override
  Future<void> seek(Duration position) => _run(() async {
    if (_current == null) return;
    final maximum = duration;
    final next = position < Duration.zero
        ? Duration.zero
        : (maximum > Duration.zero && position > maximum ? maximum : position);
    _pausedPosition = next;
    await _player.seek(next);
  });

  @override
  Future<void> skipToNext() => _run(() => _step(1));

  @override
  Future<void> skipToPrevious() => previous();

  Future<void> previous({bool restartIfPlaying = true}) => _run(() async {
    if (_current == null) return;
    if (restartIfPlaying &&
        (!_player.hasPrevious || position > const Duration(seconds: 3))) {
      _pausedPosition = Duration.zero;
      await _player.seek(Duration.zero);
    } else {
      await _step(-1);
    }
  });

  Future<void> _step(int direction) async {
    if (_current == null) return;
    final index = direction > 0 ? _player.nextIndex : _player.previousIndex;
    if (index == null) return;
    _direction = direction;
    await _jump(index);
  }

  Future<void> _jump(int index) async {
    if (index < 0 || index >= _entries.length) return;
    _epoch++;
    _failed.clear();
    _pausedPosition = Duration.zero;
    try {
      await _player.seek(Duration.zero, index: index);
    } on PlayerException catch (error) {
      _report(error);
      _failed.add(_entries[index].token);
      await _recover(index);
    }
    if (_player.playing &&
        _player.processingState == ProcessingState.completed) {
      await _player.seek(Duration.zero, index: _player.currentIndex);
    }
  }

  @override
  Future<void> skipToQueueItem(int index) async {
    final items = queue.value;
    if (index < 0 || index >= items.length) return;
    final token = int.tryParse(items[index].id);
    if (token != null) await playQueueTrack(token);
  }

  Future<void> playQueueTrack(int token) => _run(() async {
    final index = _entries.indexWhere((entry) => entry.token == token);
    if (index < 0) return;
    _direction = index >= (_player.currentIndex ?? 0) ? 1 : -1;
    await _jump(index);
    if (!_failed.contains(_current?.token)) _startPlaying();
  });

  List<int> get _playOrder => _shuffle
      ? _order.indices.toList(growable: false)
      : List.generate(_entries.length, (index) => index, growable: false);

  Future<void> enqueue(Track track, {bool next = false}) => _run(() async {
    if (_entries.isEmpty) {
      await _replace([track], 0, preload: false);
      return;
    }
    final current = _player.currentIndex ?? 0;
    final index = next ? current + 1 : _entries.length;
    final entry = QueueTrack(_sequence++, track);
    _entries.insert(index, entry);
    _order.insertionAfter = next ? current : null;
    _order.appendInOrder = !next;
    await _player.insertAudioSource(index, _source(entry));
  });

  Future<void> removeQueueTrack(int token) => _run(() async {
    final index = _entries.indexWhere((entry) => entry.token == token);
    if (index < 0) return;
    if (_entries.length == 1) {
      await _clearAll();
      return;
    }
    if (_current?.token == token) {
      final order = _playOrder;
      final position = order.indexOf(index);
      final replacement = order[(position + 1) % order.length];
      await _jump(replacement);
    }
    _entries.removeAt(index);
    await _player.removeAudioSourceAt(index);
  });

  Future<void> reorderQueue(int token, int? beforeToken) => _run(() async {
    final from = _entries.indexWhere((entry) => entry.token == token);
    final target = beforeToken == null
        ? null
        : _entries.indexWhere((entry) => entry.token == beforeToken);
    if (from < 0 || target == -1 || target == from) return;
    if (_shuffle) {
      final order = _playOrder.toList()..remove(from);
      order.insert(target == null ? order.length : order.indexOf(target), from);
      _order.scheduledOrder = order;
      await _player.shuffle();
    } else {
      final to = target == null
          ? _entries.length - 1
          : (target > from ? target - 1 : target);
      if (to == from) return;
      _entries.insert(to, _entries.removeAt(from));
      await _player.moveAudioSource(from, to);
    }
  });

  Future<void> clearUpcoming() => _run(() async {
    final current = _player.currentIndex;
    if (current == null) {
      await _clearAll();
      return;
    }
    if (current + 1 < _entries.length) {
      await _player.removeAudioSourceRange(current + 1, _entries.length);
      _entries.removeRange(current + 1, _entries.length);
    }
    if (current > 0) {
      await _player.removeAudioSourceRange(0, current);
      _entries.removeRange(0, current);
    }
  });

  Future<void> clearQueue() => _run(_clearAll);

  Future<void> _clearAll() async {
    _epoch++;
    _ownsPlaybackSession = true;
    _entries = [];
    _pausedPosition = Duration.zero;
    await _player.stop();
    await _player.clearAudioSources();
    await _session?.setActive(false);
  }

  LoopMode get _loopMode => switch (_repeat) {
    RepeatSetting.off => LoopMode.off,
    RepeatSetting.all => LoopMode.all,
    RepeatSetting.one => LoopMode.one,
  };

  Future<void> toggleShuffle() => _run(() => _changeShuffle(!_shuffle));

  @override
  Future<void> setShuffleMode(AudioServiceShuffleMode shuffleMode) =>
      _run(() => _changeShuffle(shuffleMode != AudioServiceShuffleMode.none));

  Future<void> _changeShuffle(bool value) async {
    if (value == _shuffle) return;
    if (value && _entries.isNotEmpty) await _player.shuffle();
    await _player.setShuffleModeEnabled(value);
    _shuffle = value;
  }

  Future<void> cycleRepeat() => _run(
    () => _changeRepeat(
      RepeatSetting.values[(_repeat.index + 1) % RepeatSetting.values.length],
    ),
  );

  @override
  Future<dynamic> customAction(String name, [Map<String, dynamic>? extras]) =>
      switch (name) {
        'athene.shuffle' => toggleShuffle(),
        'athene.repeat' => cycleRepeat(),
        _ => super.customAction(name, extras),
      };

  @override
  Future<void> setRepeatMode(AudioServiceRepeatMode repeatMode) => _run(
    () => _changeRepeat(switch (repeatMode) {
      AudioServiceRepeatMode.none => RepeatSetting.off,
      AudioServiceRepeatMode.one => RepeatSetting.one,
      _ => RepeatSetting.all,
    }),
  );

  Future<void> _changeRepeat(RepeatSetting value) async {
    _repeat = value;
    await _player.setLoopMode(_loopMode);
  }

  void startSleepTimer(Duration? delay) {
    _sleep?.cancel();
    sleepDeadline.value = delay == null ? null : DateTime.now().add(delay);
    _sleep = delay == null
        ? null
        : Timer(delay, () {
            sleepDeadline.value = null;
            unawaited(pause());
          });
  }

  void _onInterruption(AudioInterruptionEvent event) {
    unawaited(
      _run(() async {
        if (event.begin) {
          if (event.type == AudioInterruptionType.duck &&
              preferences.interruption == InterruptionMode.duck) {
            await _player.setVolume(.24);
            return;
          }
          if (!_interrupted) _resumeAfterFocus = _player.playing;
          _interrupted = true;
          _pausedPosition = position;
          await _player.pause();
        } else {
          await _player.setVolume(1);
          if (event.type == AudioInterruptionType.duck && !_interrupted) return;
          final resume =
              _resumeAfterFocus &&
              preferences.resumeAfterInterruption &&
              event.type != AudioInterruptionType.unknown;
          _resumeAfterFocus = false;
          _interrupted = false;
          if (resume) _startPlaying();
        }
      }),
    );
  }

  void _onDecodeError(PlayerException error) {
    final epoch = _epoch;
    final index = error.index ?? _player.currentIndex;
    if (index == null || index < 0 || index >= _entries.length) return;
    final token = _entries[index].token;
    unawaited(
      _run(() async {
        if (epoch != _epoch ||
            index >= _entries.length ||
            _entries[index].token != token ||
            !_failed.add(token)) {
          return;
        }
        _report(error);
        await _recover(index);
      }),
    );
  }

  Future<bool> _recover(int failingIndex) async {
    final order = _playOrder;
    if (order.isEmpty) return false;
    final after = order.indexOf(failingIndex) + 1;
    final possibilities = [...order.skip(after), ...order.take(after)];
    for (final candidate in possibilities) {
      if (_failed.length >= 5) break;
      final token = _entries[candidate].token;
      if (_failed.contains(token)) continue;
      try {
        await _player.seek(Duration.zero, index: candidate);
        if (_player.processingState == ProcessingState.idle) {
          await _player.load();
        }
        return true;
      } on PlayerException {
        _failed.add(token);
      }
    }
    await _player.pause();
    return false;
  }

  void _onEngineUpdate() {
    if (_handlingCommand || _publishScheduled || _disposed) return;
    _publishScheduled = true;
    scheduleMicrotask(() {
      _publishScheduled = false;
      if (_handlingCommand || _disposed) return;
      if (frame.value.current != _current) _direction = 1;
      _publish();
      unawaited(
        _commands.synchronized(() async {
          if (_disposed) return;
          await _recordState();
          await _saveSafely();
        }),
      );
    });
  }

  MediaItem _mediaItem(QueueTrack entry, {Uri? artwork, Duration? duration}) =>
      MediaItem(
        id: entry.token.toString(),
        title: entry.track.title,
        artist: entry.track.artistLabel,
        album: entry.track.albumLabel,
        duration:
            duration ??
            (entry.track.durationMs > 0 ? entry.track.duration : null),
        artUri: artwork,
        extras: {'trackId': entry.track.id},
      );

  void _publish() {
    final current = _current;
    final processing = _player.processingState;
    final completed = processing == ProcessingState.completed;
    final playing = _player.playing && !completed;
    final loading =
        processing == ProcessingState.loading ||
        processing == ProcessingState.buffering;
    final old = frame.value;
    final next = _player.hasNext;
    if (old.current != current ||
        old.playing != playing ||
        old.loading != loading ||
        old.shuffle != _shuffle ||
        old.repeat != _repeat ||
        old.direction != _direction ||
        old.canAdvance != next) {
      frame.value = PlayerFrame(
        current: current,
        playing: playing,
        loading: loading,
        shuffle: _shuffle,
        repeat: _repeat,
        direction: _direction,
        canAdvance: next,
      );
    }
    final ordered = [
      for (final index in _playOrder)
        if (index < _entries.length) _entries[index],
    ];
    if (!listEquals(upcoming.value, ordered)) {
      upcoming.value = List.unmodifiable(ordered);
    }
    // Bound the media-session parcel when a user queues an entire library.
    const systemQueueSize = 96;
    final currentIndex = current == null ? -1 : ordered.indexOf(current);
    final start = (currentIndex - systemQueueSize ~/ 2).clamp(
      0,
      ordered.length > systemQueueSize ? ordered.length - systemQueueSize : 0,
    );
    final window = ordered
        .skip(start)
        .take(systemQueueSize)
        .toList(growable: false);
    if (queue.value.length != window.length ||
        !listEquals(
          queue.value.map((item) => item.id).toList(),
          window.map((entry) => entry.token.toString()).toList(),
        )) {
      queue.add(window.map(_mediaItem).toList(growable: false));
    }
    final currentDuration = current == null ? Duration.zero : duration;
    final trackChanged = _publishedTrack != current;
    if (trackChanged) {
      _publishedTrack = current;
      _publishedArtwork = fallbackArtwork;
    }
    if (trackChanged || _publishedDuration != currentDuration) {
      _publishedDuration = currentDuration;
      _publishMediaItem();
    }
    if (trackChanged && current != null) unawaited(_publishArtwork(current));
    final android = defaultTargetPlatform == TargetPlatform.android;
    final seekable = currentDuration > Duration.zero;
    playbackState.add(
      PlaybackState(
        controls: [
          if (current != null) MediaControl.skipToPrevious,
          if (current != null) playing ? MediaControl.pause : MediaControl.play,
          if (current != null && next) MediaControl.skipToNext,
          if (current != null && android) ...[
            if (_entries.length > 1)
              MediaControl.custom(
                androidIcon: _shuffle
                    ? 'drawable/ic_media_shuffle_on'
                    : 'drawable/ic_media_shuffle',
                label: _shuffle ? 'Turn shuffle off' : 'Turn shuffle on',
                name: 'athene.shuffle',
              ),
            MediaControl.custom(
              androidIcon: switch (_repeat) {
                RepeatSetting.off => 'drawable/ic_media_repeat',
                RepeatSetting.all => 'drawable/ic_media_repeat_all',
                RepeatSetting.one => 'drawable/ic_media_repeat_one',
              },
              label: switch (_repeat) {
                RepeatSetting.off => 'Repeat off. Turn on repeat all',
                RepeatSetting.all => 'Repeat all. Switch to repeat one',
                RepeatSetting.one => 'Repeat one. Turn off repeat',
              },
              name: 'athene.repeat',
            ),
          ] else if (current != null)
            MediaControl.stop,
        ],
        androidCompactActionIndices: current == null
            ? const []
            : next
            ? const [0, 1, 2]
            : const [0, 1],
        systemActions: current == null
            ? const {}
            : {
                MediaAction.stop,
                if (seekable) ...{
                  MediaAction.seek,
                  MediaAction.seekForward,
                  MediaAction.seekBackward,
                },
              },
        processingState: switch (processing) {
          ProcessingState.idle =>
            current != null && _player.playing
                ? AudioProcessingState.loading
                : AudioProcessingState.idle,
          ProcessingState.loading => AudioProcessingState.loading,
          ProcessingState.buffering => AudioProcessingState.buffering,
          ProcessingState.ready => AudioProcessingState.ready,
          ProcessingState.completed => AudioProcessingState.completed,
        },
        playing: playing,
        updatePosition: position,
        bufferedPosition: _player.bufferedPosition,
        speed: _player.speed,
        queueIndex: currentIndex < 0 ? null : currentIndex - start,
        shuffleMode: _shuffle
            ? AudioServiceShuffleMode.all
            : AudioServiceShuffleMode.none,
        repeatMode: switch (_repeat) {
          RepeatSetting.off => AudioServiceRepeatMode.none,
          RepeatSetting.all => AudioServiceRepeatMode.all,
          RepeatSetting.one => AudioServiceRepeatMode.one,
        },
      ),
    );
    if (playing && _checkpoint == null) {
      _checkpoint = Timer.periodic(
        const Duration(seconds: 5),
        (_) => unawaited(checkpoint()),
      );
    } else if (!playing) {
      _checkpoint?.cancel();
      _checkpoint = null;
    }
  }

  void _publishMediaItem() {
    final entry = _publishedTrack;
    mediaItem.add(
      entry == null
          ? null
          : _mediaItem(
              entry,
              artwork: _publishedArtwork,
              duration: _publishedDuration > Duration.zero
                  ? _publishedDuration
                  : null,
            ),
    );
  }

  Future<void> _publishArtwork(QueueTrack entry) async {
    try {
      final artwork = await media.artwork(entry.track, 512);
      if (!_disposed && _publishedTrack == entry && artwork != null) {
        _publishedArtwork = Uri.file(artwork);
        _publishMediaItem();
      }
    } catch (error) {
      debugPrint('Playback artwork: $error');
    }
  }

  Future<void> _recordState() async {
    try {
      final current = _current;
      if (_historyTrack != current) {
        _listening.stop();
        await _persistHistory();
        _listening.reset();
        _historyTrack = current;
        _historyId = null;
      }
      final playing =
          current != null &&
          _player.playing &&
          _player.processingState == ProcessingState.ready;
      if (playing) {
        _listening.start();
      } else {
        _listening.stop();
        await _persistHistory();
      }
    } catch (error, stack) {
      debugPrint('Playback history: $error\n$stack');
    }
  }

  Future<void> _persistHistory() async {
    final track = _historyTrack;
    final elapsed = _listening.elapsedMilliseconds;
    if (track == null || elapsed < 1000) return;
    if (_historyId case final id?) {
      await repository.recordListening(id, elapsed);
    } else {
      _historyId = await repository.recordPlay(track.track.id, elapsed);
    }
  }

  Future<void> _saveSafely() async {
    if (!preferences.resume || !_ownsPlaybackSession) return;
    try {
      final index = _player.currentIndex ?? 0;
      await repository.saveSession(
        Session(
          queue: _entries.map((entry) => entry.track.id).toList(),
          index: index,
          position: position,
          repeat: _repeat,
          shuffle: _shuffle,
          order: _playOrder,
        ),
      );
    } catch (error, stack) {
      debugPrint('Playback session: $error\n$stack');
    }
  }

  Future<void> checkpoint() => _commands.synchronized(() async {
    if (_disposed) return;
    try {
      await _persistHistory();
    } catch (error, stack) {
      debugPrint('Playback checkpoint: $error\n$stack');
    }
    await _saveSafely();
  });

  @override
  Future<void> onTaskRemoved() => checkpoint();

  Future<void> dispose() async {
    _disposed = true;
    _checkpoint?.cancel();
    _sleep?.cancel();
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    await _player.dispose();
    await errors.close();
    frame.dispose();
    upcoming.dispose();
    sleepDeadline.dispose();
  }
}
